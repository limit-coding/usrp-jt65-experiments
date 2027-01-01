function result=run_accel_preflight(outDir)
if nargin<1
    root=fileparts(fileparts(fileparts(mfilename('fullpath'))));
    outDir=fullfile(root,'outputs','jt65_accelerated_20261027','preflight_v3');
end
if ~exist(outDir,'dir'), mkdir(outDir); end
c=accel_config; rng(2026102701); rows=cell(6,10);
texts={'CQ K1ABC FN42','SHORTFRAME001','SHORTFRAME002','SHORTFRAME003','SHORTFRAME004','SHORTFRAME005'};
for k=1:6
    [wave,message,bits]=accel_wave(texts{k}); %#ok<ASGLU>
    start=round((.08+.18*rand)*c.physicalFs); cfo=-500+1000*rand;
    signal=complex(zeros(round(3.5*c.physicalFs),1)); signal(start+(1:numel(wave)))=wave;
    signal=signal.*exp(2i*pi*cfo*(0:numel(signal)-1)'/c.physicalFs);
    snrDb=-18; if k<=2, snrDb=Inf; end
    variance=c.physicalFs/(c.referenceBandwidthPhysical*10^(snrDb/10));
    noise=sqrt(variance/2)*(randn(size(signal))+1i*randn(size(signal)));
    raw=signal+noise;
    path=fullfile(outDir,sprintf('preflight_%06d.wav',k));
    r=accel_decode(raw,path,fullfile(outDir,'preflight_work'));
    correct=any(strcmp(r.messages,texts{k}));
    indices=r.sync.rawStart+(0:c.frameSamples-1);
    frame=raw(indices).*exp(-2i*pi*(c.syncPhysicalHz+r.sync.physicalCfoHz)*(indices'-1)/c.physicalFs);
    sm=accel_spectral_snr(frame,bits); measured=sm.snr2500Db;
    rows(k,:)={texts{k},snrDb,measured,r.officialSnr2500Db,correct,start/c.physicalFs,r.sync.physicalStartSeconds,cfo,r.sync.physicalCfoHz,r.sync.sampleCount};
    save(fullfile(outDir,sprintf('preflight_%06d.mat',k)),'raw','message','bits','r','c','snrDb','start','cfo');
    fid=fopen(fullfile(outDir,sprintf('preflight_%06d_official.txt',k)),'w'); fprintf(fid,'%s',r.official.output); fclose(fid);
    fprintf('Preflight %d/6 SNR=%g physicalStart=%.6f recovered=%.6f CFO=%.3f recovered=%.3f correct=%d\n',k,snrDb,start/c.physicalFs,r.sync.physicalStartSeconds,cfo,r.sync.physicalCfoHz,correct);
end
T=cell2table(rows,'VariableNames',{'Message','TargetSnr2500Db','InputSnr2500Db','OfficialSnr2500Db','OfficialCorrect','TrueStartSeconds','EstimatedStartSeconds','TrueCfoHz','EstimatedCfoHz','ExtractedSamples'});
writetable(T,fullfile(outDir,'preflight.csv'));
result=struct('configuration',c,'allCorrect',all(T.OfficialCorrect),'frameSamplesUnchanged',all(T.ExtractedSamples==516096));
fid=fopen(fullfile(outDir,'preflight.json'),'w'); fprintf(fid,'%s',jsonencode(result,PrettyPrint=true)); fclose(fid);
assert(result.allCorrect && result.frameSamplesUnchanged,'Accelerated preflight did not pass');
end
