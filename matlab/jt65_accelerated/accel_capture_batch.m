function record=accel_capture_batch(outDir,tag,txGain,mode,message,statusFile,opts)
% Real RF keeps the original 516096 samples at 204800 Sa/s per frame.
% opts (optional struct, defaults reproduce the original test):
%   amplitude        digital TX amplitude, default 0.1 (lower it for low-SNR tests)
%   txOffsetHz       TX LO offset relative to RX, default 0 (frequency-sync test)
%   extraLeadSeconds extra silence before frame 1, default 0 (time-delay sync test)
if nargin<4,mode='single';end
if nargin<5,message='HELLO';end
if nargin<6,statusFile='';end
if nargin<7,opts=struct;end
serial=strtrim(getenv('USRP_SERIAL'));
assert(~isempty(serial),'Set USRP_SERIAL to the connected B210 serial number before capturing.');
defaults=struct('amplitude',.1,'txOffsetHz',0,'extraLeadSeconds',0);
for f=fieldnames(defaults)', if ~isfield(opts,f{1}), opts.(f{1})=defaults.(f{1}); end, end
assert(opts.amplitude>0 && opts.amplitude<=1 && abs(opts.txOffsetHz)<=600 && opts.extraLeadSeconds>=0 && opts.extraLeadSeconds<=0.35, ...
    'amplitude (0,1], |txOffsetHz|<=600 (sync search is +-800 Hz), extraLeadSeconds [0,0.35] (sync searches the first 1.0 s)');
gate=jsondecode(fileread(fullfile(outDir,'preflight_v3','preflight.json')));
assert(gate.allCorrect && gate.frameSamplesUnchanged,'Short-frame preflight must pass');
assert(txGain>=0 && txGain<=40);
c=accel_config; plan=accel_test_plan(mode,message); count=plan.frames;
if opts.extraLeadSeconds>0
    plan.leadSamples=plan.leadSamples+round(opts.extraLeadSeconds*c.physicalFs);
    plan.captureSamples=ceil((plan.leadSamples+count*c.frameSamples+75*c.chunk)/plan.streamChunk)*plan.streamChunk;
    plan.captureSeconds=plan.captureSamples/c.physicalFs;
end
N=plan.captureSamples; streamChunk=plan.streamChunk; streamBlocks=N/streamChunk;
folder=fullfile(outDir,tag); assert(~exist(folder,'dir'),'Do not overwrite an RF batch'); mkdir(folder);
texts=plan.texts; sourceBits=plan.sourceBits; amplitude=opts.amplitude;
% Preserve the exact random messages before touching the radio.
messagePlan=table((1:count)',string(texts),'VariableNames',{'Frame','GeneratedMessage'});
writetable(messagePlan,fullfile(folder,'generated_messages.csv'));
fid=fopen(fullfile(folder,'test_plan.json'),'w');
fprintf(fid,'%s',jsonencode(plan,PrettyPrint=true));fclose(fid);
% Prepare samples before RF. Keep disk I/O outside the timed TX/RX loop.
txPath=fullfile(folder,'tx_spool.f32');accel_prepare_tx(txPath,plan,amplitude);
txDelete=onCleanup(@()delete(txPath));
tf=fopen(txPath,'r','ieee-le');assert(tf>=0);txFileClose=onCleanup(@()fclose(tf));
[pairs,readCount]=fread(tf,[2,N],'*single');assert(readCount==2*N,'TX spool ended early');
txWave=complex(pairs(1,:).',pairs(2,:).');clear pairs txFileClose txDelete;
raw=complex(zeros(N,1,'single')); % 70 frames: TX+RX buffers total 557 MiB.
rawFile='received_iq.f32';rf=fopen(fullfile(folder,rawFile),'w','ieee-le');assert(rf>=0);
rxFileClose=onCleanup(@()fclose(rf));
over=zeros(streamBlocks,1); under=over; lengths=over; timestamps=over;
record=struct('tag',tag,'mode',mode,'frames',count,'transportValid',false, ...
    'captureComplete',false,'rawFile',rawFile,'rawSamplesWritten',0);
save(fullfile(folder,'capture.mat'),'texts','sourceBits','record','c','plan','-v7.3');
clipCount=0;
tx=comm.SDRuTransmitter('Platform','B210','SerialNum',serial, ...
    'CenterFrequency',433e6+opts.txOffsetHz,'Gain',txGain,'MasterClockRate',c.masterClock, ...
    'InterpolationFactor',c.rateFactor,'ChannelMapping',c.txChannel);
ct=onCleanup(@()release(tx));
rx=comm.SDRuReceiver('Platform','B210','SerialNum',serial, ...
    'CenterFrequency',433e6,'Gain',50,'MasterClockRate',c.masterClock, ...
    'DecimationFactor',c.rateFactor,'ChannelMapping',c.rxChannel,'ReceiveAntennaPort','RX2', ...
    'SamplesPerFrame',streamChunk,'OutputDataType','single');
cr=onCleanup(@()release(rx));
fprintf('设备预热：仅发送保护零样本，尚未开始本组消息帧。\n');
zero=complex(zeros(streamChunk,1,'single')); ready=0; elapsed=tic;
while ready<20
    assert(toc(elapsed)<30,'Radio startup timed out');
    tx(zero); [~,n,o]=rx();
    if n==streamChunk && o==0, ready=ready+1; else, ready=0; end
end
txInfo=info(tx); rxInfo=info(rx);
fprintf('Actual TX rate %.12f; RX rate %.12f Sa/s\n',txInfo.BasebandSampleRate,rxInfo.BasebandSampleRate);
fid=fopen(fullfile(folder,'radio_info.json'),'w'); fprintf(fid,'%s',jsonencode(struct('tx',txInfo,'rx',rxInfo),PrettyPrint=true)); fclose(fid);
assert(abs(txInfo.BasebandSampleRate-204800)<.01 && abs(rxInfo.BasebandSampleRate-204800)<.01,'Unexpected actual radio sample rate');
% info may stall streaming; warm the queues again before measurement.
for k=1:20, tx(zero); rx(); end
% Keep one extra 200-ms zero block queued ahead of the receive loop.
% This supplies scheduling slack without altering payload samples or rate.
tx(zero);
fprintf('本组测量开始：以下欠载/溢出计数覆盖本组完整消息与保护区。\n');
for k=1:streamBlocks
    idx=(k-1)*streamChunk+(1:streamChunk);
    block=txWave(idx);
    under(k)=tx(block); [y,n,o,ts]=rx();
    block=zero;block(1:n)=y(1:n);
    clipCount=clipCount+nnz(abs(real(block))>=.99|abs(imag(block))>=.99);
    raw(idx)=block;lengths(k)=n;over(k)=o;
    if ~isempty(ts), timestamps(k)=ts(1); end
    if mod(k,25)==0 || k==streamBlocks
        progress=sprintf('收发 %d 帧：%.1f / %.1f 秒；溢出 %d，欠载 %d',count,k*streamChunk/c.physicalFs,N/c.physicalFs,sum(over),sum(under));
        fprintf('%s %s\n',tag,progress);
        if ~isempty(statusFile),sf=fopen(statusFile,'w');if sf>=0,fprintf(sf,'%s',progress);fclose(sf);end;end
    end
end
fprintf('本组采集结束，开始释放设备；后续驱动字符属于停机阶段。\n');
release(tx); release(rx); clear ct cr;
clear txWave block y;
if ~isempty(statusFile),sf=fopen(statusFile,'w');if sf>=0,fprintf(sf,'射频已停止；正在分块保存接收 IQ。');fclose(sf);end;end
for first=1:streamChunk:N,accel_write_iq(rf,raw(first:min(N,first+streamChunk-1)));end
clear rxFileClose raw;
record=struct('tag',tag,'mode',mode,'frames',count,'physicalSampleRate',c.physicalFs, ...
    'samplesPerFrame',c.frameSamples,'physicalFrameSeconds',c.physicalFrameSeconds,'activeSeconds',plan.activeSeconds, ...
    'captureSeconds',N/c.physicalFs,'virtualFrameSeconds',c.virtualFrameSeconds, ...
    'txGainDb',txGain,'txAmplitude',amplitude,'rxGainDb',50,'centerFrequencyHz',433e6, ...
    'overruns',sum(over),'underruns',sum(under),'shortReads',sum(lengths~=streamChunk),'streamChunkSamples',streamChunk, ...
    'clipFraction',clipCount/N, ...
    'txInfo',txInfo,'rxInfo',rxInfo,'rawResampled',false,'payloadFieldBitsSent',72*count);
record.testPlan=plan;record.distinctMessages=plan.distinctMessages;record.averagingEnabled=false;
record.serial=serial;record.txChannel=c.txChannel;record.rxChannel=c.rxChannel;record.receiveAntennaPort='RX2';
record.digitalClipSampleCount=clipCount;
record.txFrequencyOffsetHz=opts.txOffsetHz;record.extraLeadSeconds=opts.extraLeadSeconds;
record.rawFile=rawFile;record.rawSamplesWritten=N;record.rawFormat='interleaved float32 IQ, little-endian';
record.captureComplete=true;
record.memoryStrategy='Preallocated single-precision TX/RX RAM buffers during RF; disk I/O only before/after RF; analysis reads one frame window';
record.captureBufferBytes=16*N;
record.shortReadSampleCount=sum(max(streamChunk-lengths,0));
record.exactDroppedSamples=0;
if record.overruns>0 || record.underruns>0,record.exactDroppedSamples=NaN;end
record.dropCountMeaning='Overrun/underrun are event flags; exact dropped sample count is unknown on flagged captures';
record.transportValid=record.overruns==0 && record.underruns==0 && record.shortReads==0 && record.clipFraction==0;
save(fullfile(folder,'capture.mat'),'texts','sourceBits','record','c','over','under','lengths','timestamps','plan','-v7.3');
fid=fopen(fullfile(folder,'capture.json'),'w'); fprintf(fid,'%s',jsonencode(record,PrettyPrint=true)); fclose(fid);
disp(record);
end
