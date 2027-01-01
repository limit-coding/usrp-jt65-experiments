function exportDir=accel_export_rubric(folder)
% Export measurements from immutable IQ and official decoder output.
% Missing messages have BER=NaN, comparedBits=0; they remain frame failures.
[d,reader]=accel_open_capture(folder);a=load(fullfile(folder,'analysis.mat'));
c=d.c; fs=c.physicalFs; count=d.record.frames;
exportDir=fullfile(folder,'rubric_export'); if ~exist(exportDir,'dir'),mkdir(exportDir);end
rows=cell(count,1); symbolRows=cell(0,8); allMetrics=cell(count,1); spectral=cell(count,1);
[tx,~,~]=accel_wave(d.texts{1}); tx=double(tx)*d.record.txAmplitude;
referenceStart=median(a.T.PhysicalStartSeconds);
for k=1:count
    r=a.decoded{k}; first=(k-1)*c.frameSamples+r.sync.rawStart;
    idx=first+(0:c.frameSamples-1); frameRaw=double(accel_read_iq(reader,first,c.frameSamples));
    frame=frameRaw.*exp(-2i*pi*(c.syncPhysicalHz+r.sync.physicalCfoHz)*(idx'-1)/fs);
    m=accel_sync_metrics(frame); allMetrics{k}=m;
    payload=d.sourceBits(:,k); source=reshape(payload,6,[]).'*[32;16;8;4;2;1];
    [gray,rs]=accel_encode(source);
    y=reshape(frame,c.symbolSamples,126); f=fft(y,[],1);
    [~,hard]=max(abs(f(2*(2:65)+1,c.data)).^2,[],1); hard=hard(:)-1;
    ungray=uint8(hard); tmp=bitshift(ungray,-1);
    while any(tmp),ungray=bitxor(ungray,tmp);tmp=bitshift(tmp,-1);end
    rxRs=reshape(reshape(double(ungray),9,7).',[],1);
    for j=1:63
        symbolRows(end+1,:)={k,j,rs(j),gray(j),hard(j),rxRs(j),c.data(j),gray(j)+2}; %#ok<AGROW>
    end
    msgs=unique(r.messages); received=strjoin(msgs,' | '); compared=0; errors=NaN; ber=NaN;
    state='未解出'; same=false;
    if numel(msgs)==1
        state='错消息'; same=strcmp(msgs{1},d.texts{k});
        if same,state='正确';end
        try
            rb=accel_pack_message(msgs{1}); compared=numel(payload);
            errors=nnz(rb(:)~=payload(:)); ber=errors/compared;
        catch
            % Unsupported received message remains a failure, not BER zero.
        end
    elseif numel(msgs)>1,state='多候选未确认';end
    lock='未达工程门限';
    if m.candidatePassed,lock='候选通过但未验证';end
    if same,lock='官方消息核对确认';end
    blocks=max(1,floor((first-1)/d.record.streamChunkSamples)+1):min(numel(d.over),ceil(idx(end)/d.record.streamChunkSamples));
    clip=nnz(abs(real(frameRaw))>=.99 | abs(imag(frameRaw))>=.99);
    valid=d.record.transportValid && all(d.over(blocks)==0 & d.under(blocks)==0);
    officialSnr=NaN;
    if ismember('OfficialSnr2500Db',a.T.Properties.VariableNames)
        officialSnr=a.T.OfficialSnr2500Db(k);
    else
        matches=regexp(r.official.output,'(?m)^\d{4}\s+(-?\d+)\s+[-+]?\d+(?:\.\d+)?\s+\d+\s+#\S*\s+[^\r\n]+','tokens');
        if numel(matches)==1,officialSnr=str2double(matches{1}{1});end
    end
    spectral{k}=accel_spectral_snr(frame,payload);
    inputSnr=spectral{k}.snr2500Db;
    leadingPad=0;trailingPad=0;
    if isfield(r.sync,'contextLeadingPaddingSamples'),leadingPad=r.sync.contextLeadingPaddingSamples;trailingPad=r.sync.contextTrailingPaddingSamples;end
    rows{k}=struct('WavContextLeadingPadSamples',leadingPad,'WavContextTrailingPadSamples',trailingPad,'Frame',k,'TxMessage',d.texts{k},'RxMessage',received,'DecodeStatus',state, ...
        'InputSnr2500Db',inputSnr,'OfficialSnr2500Db',officialSnr, ...
        'SnrMethod',spectral{k}.method,'SnrUsesQuietTime',false,'NoisePsdVirtual',spectral{k}.noisePsdVirtual, ...
        'SignalPower',spectral{k}.signalPower,'SnrSyncCandidatePassed',m.candidatePassed, ...
        'ComparedBits',compared,'BitErrors',errors,'BER',ber,'MessageMatches',same, ...
        'SyncScore',m.score,'SyncThreshold',m.threshold,'SyncCandidatePassed',m.candidatePassed,'SyncLockStatus',lock, ...
        'FrameStartInWindowSeconds',r.sync.physicalStartSeconds,'FrameStartInCaptureSeconds',(first-1)/fs, ...
        'StartDeviationFromMedianSeconds',r.sync.physicalStartSeconds-referenceStart,'AbsoluteTimingErrorSeconds',NaN, ...
        'PhysicalCfoHz',r.sync.physicalCfoHz,'VirtualCfoHz',r.sync.physicalCfoHz/c.scale, ...
        'HardGraySymbolErrorsOf63',nnz(hard~=gray),'RxOverrunFlags',sum(d.over(blocks)), ...
        'TxUnderrunFlags',sum(d.under(blocks)),'ShortReadSamples',sum(max(d.record.streamChunkSamples-d.lengths(blocks),0)), ...
        'DigitalClipSamples',clip,'DataValid',valid);
    clear frame frameRaw y f idx;
end
T=struct2table(vertcat(rows{:})); writetable(T,fullfile(exportDir,'snr_ber_per_frame.csv'));
S=cell2table(symbolRows,'VariableNames',{'Frame','SymbolIndex','TxRSCodeword','TxGrayToneIndex','RxHardGrayToneIndex','RxHardDeinterleavedRS','DataSlot','TxToneOffsetIndex'});
writetable(S,fullfile(exportDir,'encoded_and_demodulated_symbols.csv'));
sourceTable=array2table(d.sourceBits.','VariableNames',cellstr(compose('Bit%02d',1:72)));
writetable(sourceTable,fullfile(exportDir,'source_bits.csv'));
q=d.record;
if ~isfield(q,'serial'), q.serial=''; end
if ~isfield(q,'digitalClipSampleCount')
    q.digitalClipSampleCount=0;
    for offset=1:c.frameSamples:reader.sampleCount
        block=accel_read_iq(reader,offset,min(c.frameSamples,reader.sampleCount-offset+1));
        q.digitalClipSampleCount=q.digitalClipSampleCount+nnz(abs(real(block))>=.99|abs(imag(block))>=.99);
    end
    clear block;
end
q.shortReadSampleCount=sum(max(d.record.streamChunkSamples-d.lengths,0));
q.exactDroppedSamples=0; if q.overruns>0 || q.underruns>0,q.exactDroppedSamples=NaN;end
q.dropCountMeaning='Flags count events, not exact lost samples; unknown count is null, never silently zero';
if isfield(d,'timestamps') && all(diff(d.timestamps)>0)
    q.timestampGapSamples=sum(max(round(diff(d.timestamps)*fs)-d.record.streamChunkSamples,0));
else,q.timestampGapSamples=NaN;end
dataSource='USRP RF';if isfield(q,'simulationOnly') && q.simulationOnly,dataSource='AWGN simulation, no RF';end
params=struct('rawStorage',reader.kind,'rawSamples',reader.sampleCount,'dataSource',dataSource,'message',d.texts{1},'messages',{d.texts},'mode',q.mode,'frames',count,'distinctMessages',numel(unique(d.texts)),'serial',q.serial,'centerFrequencyHz',q.centerFrequencyHz, ...
    'actualTxSampleRate',q.txInfo.BasebandSampleRate,'actualRxSampleRate',q.rxInfo.BasebandSampleRate, ...
    'txGainDb',q.txInfo.Gain,'rxGainDb',q.rxInfo.Gain,'txAmplitude',q.txAmplitude, ...
    'physicalFrameSeconds',c.physicalFrameSeconds,'virtualFrameSeconds',c.virtualFrameSeconds, ...
    'frameSamples',c.frameSamples,'symbolSamples',c.symbolSamples,'symbolCount',126, ...
    'physicalToneSpacingHz',c.toneSpacingPhysical,'virtualToneSpacingHz',c.toneSpacingPhysical/c.scale, ...
    'snrReferenceBandwidthHz',2500, ...
    'wavContextPaddingMeaning','Any missing WAV lead/tail is padded outside the received payload only; 516096 received payload samples stay unchanged', ...
    'snrFormula',spectral{1}.formula,'snrMethod',spectral{1}.method,'usesQuietTime',false, ...
    'snrReferenceBandVirtualHz',[-1250 1250],'snrPhysicalReferenceBandwidthHz',c.referenceBandwidthPhysical, ...
    'absoluteTimingErrorMeaning','Unknown in unscheduled RF capture. StartDeviationFromMedian is jitter, not ground-truth timing error', ...
    'hardDemodMeaning','Independent FFT hard-decision diagnostic; not internal WSJT-X symbols. Main decoded message comes from official decoder', ...
    'syncThresholdBasis',allMetrics{1}.thresholdBasis);
summary=struct('frames',count,'correct',nnz(T.MessageMatches),'missing',nnz(strcmp(T.DecodeStatus,'未解出')), ...
    'wrongOrAmbiguous',nnz(~T.MessageMatches & ~strcmp(T.DecodeStatus,'未解出')), ...
    'successRate',nnz(T.MessageMatches)/count,'frameFailureRate',nnz(~T.MessageMatches)/count, ...
    'comparedBits',sum(T.ComparedBits),'observedBitErrors',sum(T.BitErrors,'omitnan'), ...
    'BERAmongComparedBits',sum(T.BitErrors,'omitnan')/sum(T.ComparedBits), ...
    'missingMessagesHaveBER',false,'distinctMessages',numel(unique(d.texts)),'uniqueMessageFieldBits',72*numel(unique(d.texts)),'transmittedMessageFieldBits',72*count, ...
    'transportValid',q.transportValid,'populationBerBelow001Established',false, ...
    'meets5000ComparedBits',sum(T.ComparedBits)>=5000 && q.transportValid,'comparedBitCoverage',sum(T.ComparedBits)/(72*count));
writejson(fullfile(exportDir,'test_parameters.json'),params);writejson(fullfile(exportDir,'runtime_quality.json'),q);
writejson(fullfile(exportDir,'performance_summary.json'),summary);
if isfile(fullfile(folder,'official_average.json')),copyfile(fullfile(folder,'official_average.json'),fullfile(exportDir,'official_average.json'));end
fid=fopen(fullfile(exportDir,'official_single_frame_output.txt'),'w');
for k=1:count,fprintf(fid,'Frame %d\n%s\n',k,a.decoded{k}.official.output);end
fclose(fid);
save(fullfile(exportDir,'measurements.mat'),'T','S','params','summary','q','allMetrics','spectral');
% Three requested figure classes, all based on actual captured IQ.
first=a.decoded{1}.sync.rawStart; received=double(accel_read_iq(reader,first,c.frameSamples));
set(groot,'defaultAxesFontName','Arial','defaultTextFontName','Arial');
fig=figure('Visible','off','Color','w','Position',[100 100 1250 760]); clean=onCleanup(@()close(fig));
tiledlayout(fig,2,2,'Padding','compact');
nexttile; ii=1:numel(tx);plot((ii-1)/fs,real(tx(ii)));grid on;xlim([0 2.52]);title('TX reference: original 516096 samples');xlabel('Physical time (s)');ylabel('I amplitude');
nexttile;ii=1:128;plot((ii-1)/fs,[real(tx(ii)),imag(tx(ii))]);grid on;title('TX first 0.625 ms');xlabel('Physical time (s)');ylabel('Amplitude');legend('I','Q');
nexttile;ii=1:32:numel(received);plot((ii-1)/fs,real(received(ii)));grid on;title('RX raw IQ, frame 1 (display decimated)');xlabel('Physical time (s)');ylabel('I amplitude');
nexttile;plot(T.Frame,T.FrameStartInWindowSeconds,'o-');grid on;title('Detected start within each physical window');xlabel('Frame');ylabel('Physical seconds');
sgtitle(sprintf('Accelerated JT65B | RF 2.52 s/frame | TX %g dB | RX %g dB',q.txGainDb,q.rxGainDb));
exportgraphics(fig,fullfile(exportDir,'01_time_waveforms.png'),'Resolution',160);clear clean;
fig=figure('Visible','off','Color','w','Position',[100 100 1250 650]);clean=onCleanup(@()close(fig));tiledlayout(fig,1,2,'Padding','compact');
[pt,ft]=pwelch(tx,hann(4096),2048,8192,fs,'centered');[pr,fr]=pwelch(received,hann(4096),2048,8192,fs,'centered');
nexttile;plot(ft/1000,10*log10(pt));grid on;xlim([18 34]);title('TX baseband spectrum');xlabel('Physical baseband frequency (kHz)');ylabel('PSD (dBFS/Hz)');
nexttile;plot(fr/1000,10*log10(pr));hold on;yline(10*log10(spectral{1}.noisePsdPhysical),'--','Active-frame spectral N0');grid on;xlim([18 34]);title('RX raw spectrum: frame 1');xlabel('Physical baseband frequency (kHz)');ylabel('PSD (dBFS/Hz)');
sgtitle(sprintf('Tone spacing %.0f Hz physical / %.5f Hz virtual | displayed SNR reference 2500 Hz',c.toneSpacingPhysical,c.toneSpacingPhysical/c.scale));
exportgraphics(fig,fullfile(exportDir,'02_spectra.png'),'Resolution',160);clear clean;
fig=figure('Visible','off','Color','w','Position',[100 100 1250 760]);clean=onCleanup(@()close(fig));tiledlayout(fig,2,1,'Padding','compact');
[~,f,t,p]=spectrogram(tx,hann(4096),2048,8192,fs,'centered');keep=f>=22000 & f<=32000;
nexttile;imagesc(t,f(keep)/1000,10*log10(p(keep,:)));axis xy;clim([max(10*log10(p(:)))-70 max(10*log10(p(:)))]);colorbar;title('TX reference waterfall');xlabel('Physical time (s)');ylabel('Physical baseband kHz');
[~,f,t,p]=spectrogram(received,hann(4096),2048,8192,fs,'centered');keep=f>=22000 & f<=32000;
nexttile;imagesc(t,f(keep)/1000,10*log10(p(keep,:)));axis xy;clim(10*log10(spectral{1}.noisePsdPhysical)+[-8 15]);colorbar;title('RX raw waterfall: frame 1, no message-based denoising');xlabel('Physical time (s)');ylabel('Physical baseband kHz');
sgtitle('Same 2.52 s physical frame; colour = PSD (dBFS/Hz)');exportgraphics(fig,fullfile(exportDir,'03_waterfalls.png'),'Resolution',160);clear clean;
fig=figure('Visible','off','Color','w','Position',[100 100 1250 650]);clean=onCleanup(@()close(fig));tiledlayout(fig,1,2,'Padding','compact');
nexttile;plot(T.Frame,T.InputSnr2500Db,'o-');hold on;plot(T.Frame,T.OfficialSnr2500Db,'s');grid on;xlabel('Frame');ylabel('SNR (dB, 2500 Hz)');legend('Active-frame spectral / 2500 Hz','WSJT-X report');title('Per-frame SNR');
nexttile;ok=T.ComparedBits>0;scatter(T.InputSnr2500Db(ok),T.BER(ok),50,'filled');hold on;
scatter(T.InputSnr2500Db(~ok),ones(nnz(~ok),1)*1.08,60,'x');ylim([-.05 1.2]);grid on;xlabel('Input SNR (dB, 2500 Hz)');ylabel('BER on compared bits');
yticks([0 .25 .5 .75 1 1.08]);yticklabels({'0','.25','.5','.75','1','Missing'});title('Missing frames have undefined BER, not zero');
sgtitle(sprintf('Official correct %d/%d | compared %d bits | observed errors %d | distinct messages %d',summary.correct,count,summary.comparedBits,summary.observedBitErrors,summary.distinctMessages));
exportgraphics(fig,fullfile(exportDir,'04_snr_ber.png'),'Resolution',160);clear clean;
fig=figure('Visible','off','Color','w','Position',[100 100 1250 650]);clean=onCleanup(@()close(fig));tiledlayout(fig,1,2,'Padding','compact');
nexttile;plot(T.Frame,T.SyncScore,'o-');hold on;yline(6,'--','Engineering threshold 6');grid on;title('Sync contrast score (not calibrated Pfa)');xlabel('Frame');ylabel('Score');
nexttile;plot(T.Frame,T.PhysicalCfoHz,'o-');grid on;title('Frequency offset estimate');xlabel('Frame');ylabel('Physical Hz');
exportgraphics(fig,fullfile(exportDir,'05_sync.png'),'Resolution',160);clear clean;
% Phase continuity at the first tone change of the TX reference (accel_wave accumulates phase per symbol).
N=c.symbolSamples; dphi=angle(tx(2:end).*conj(tx(1:end-1)));
b=find(abs(dphi((1:125)*N+1)-dphi((1:125)*N-1))>1e-3,1)*N; if isempty(b),b=N;end
toneBefore=(dphi(b-1)*fs/(2*pi)-c.syncPhysicalHz)/c.toneSpacingPhysical;
toneAfter=(dphi(b+1)*fs/(2*pi)-c.syncPhysicalHz)/c.toneSpacingPhysical;
jumpDeg=rad2deg(angle(tx(b+1)*conj(tx(b))*exp(-1i*dphi(b-1)))); % extra phase beyond the old tone's increment
W=64; n=b-W+1:b+W; x=tx(n)/abs(tx(b)); tm=(n-b-.5)/fs*1e3;
ph=rad2deg(unwrap(angle(x))); ph=ph-(ph(W)+ph(W+1))/2;
cjk='PingFang SC'; if ~ismac,cjk='Microsoft YaHei';end
fig=figure('Visible','off','Color','w','Position',[100 100 1250 820]);clean=onCleanup(@()close(fig));tiledlayout(fig,2,1,'Padding','compact');
nexttile;plot(tm,real(x),'LineWidth',1.6);hold on;plot(tm,imag(x),'LineWidth',1.1);xline(0,'--k','符号切换');
grid on;ylim([-1.1 1.1]);ylabel('幅度');legend('I = cos(相位)','Q = sin(相位)','Location','northeast');
nexttile;plot(tm,ph,'LineWidth',1.8,'Color',[.65 .23 .2]);xline(0,'--k','符号切换');grid on;
xlabel('距符号切换的时间（毫秒）');ylabel('相对相位（度，展开）');
text(tm(3),ph(3),sprintf('  相位连续，斜率改变 = 频率改变；切换点额外相位跳变 %.2g°',jumpDeg),'VerticalAlignment','bottom');
sgtitle(sprintf('JT65 符号切换处的相位连续（第 %d→%d 符号，音调 %d → %d，发射端参考波形）',b/N,b/N+1,round(toneBefore),round(toneAfter)));
set(findall(fig,'-property','FontName'),'FontName',cjk);
exportgraphics(fig,fullfile(exportDir,'07_phase_continuity.png'),'Resolution',160);clear clean;
fig=figure('Visible','off','Color','w','Position',[100 100 1300 600]);clean=onCleanup(@()close(fig));
labels={'Message: 72 bits','RS(63,12): 63 x 6 bits','Interleave + Gray map','126 slots / 4096 samples', ...
    'USRP TX/RX: 204800 Sa/s','Physical sync + CFO correction','Same IQ at virtual 11025 Sa/s','12000 Hz WAV / official JT65B'};
for k=1:8
    col=mod(k-1,4);row=floor((k-1)/4);x=.035+.245*col;y=.70-.42*row;
    annotation(fig,'textbox',[x y .215 .16],'String',labels{k},'HorizontalAlignment','center','VerticalAlignment','middle', ...
        'FontSize',13,'BackgroundColor',[.9 .96 .96],'EdgeColor',[0 .46 .49]);
    if col<3,annotation(fig,'arrow',[x+.215 x+.24],[y+.08 y+.08]);end
end
annotation(fig,'textbox',[.03 .03 .94 .14],'String', ...
    sprintf('RF = 2.52 s/frame; virtual = 46.811 s. %d frames, %d distinct messages, %d transmitted message-field bits. Active-frame spectral SNR: virtual 2500 Hz.',count,summary.distinctMessages,72*count), ...
    'EdgeColor','none','FontSize',13,'HorizontalAlignment','center');
annotation(fig,'arrow',[.88 .14],[.69 .46]);
exportgraphics(fig,fullfile(exportDir,'06_system_flow.png'),'Resolution',160);clear clean;
fid=fopen(fullfile(exportDir,'README.txt'),'w');fprintf(fid,[ ...
    'Accelerated JT65B rubric export. RF frame = 2.52 s; virtual frame = 46.8114 s.\n' ...
    'snr_ber_per_frame.csv is the primary performance table. Missing/ambiguous messages: BER NaN, ComparedBits 0.\n' ...
    'BERAmongComparedBits excludes missing outputs and MUST be read with frameFailureRate. No long-term BER certificate.\n' ...
    'Each decoded message is compared over 72 bits; summary records frame count and distinct-message count. Missing frames are excluded from compared bits.\n' ...
    'InputSnr2500Db uses the active-frame two-sided spectrum, virtual 2500 Hz reference, with Hann ENBW correction; no quiet-time noise samples.\n' ...
    'OfficialSnr2500Db is the WSJT-X integer report on decoded frames only; TX gain is NOT SNR.\n' ...
    'Hard symbols are diagnostic FFT decisions, not the internal official decoder soft symbols.\n' ...
    'Sync threshold 6 is an engineering check, not a guaranteed lock or calibrated false-alarm rate.\n' ...
    'Absolute RF timing error is unavailable without a shared scheduled TX reference; relative timing jitter is separate.\n' ...
    'Raw IQ and prior analysis files are unchanged. PNG plots are derived exports.\n']);fclose(fid);
fprintf('RUBRIC_EXPORT_DONE %s\n',exportDir);
accel_write_export_html(exportDir);
end
function writejson(path,value)
fid=fopen(path,'w');fprintf(fid,'%s',jsonencode(value,PrettyPrint=true));fclose(fid);
end
