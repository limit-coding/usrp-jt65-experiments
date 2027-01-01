function T=accel_analyze_batch(folder,statusFile)
if nargin<2,statusFile='';end
[d,reader]=accel_open_capture(folder);c=d.c;count=numel(d.texts);
rows=cell(count,14); decoded=cell(count,1); spectral=cell(count,1);
for k=1:count
    offset=(k-1)*c.frameSamples;
    last=min(reader.sampleCount,offset+round(4.2*c.physicalFs));
    window=double(accel_read_iq(reader,offset+1,last-offset));
    path=fullfile(folder,sprintf('frame_%06d.wav',k));
    r=accel_decode(window,path,fullfile(folder,'official_work'));
    messages=unique(r.messages); correct=numel(messages)==1 && strcmp(messages{1},d.texts{k});
    missing=isempty(messages); wrong=~missing && ~correct;
    errors=NaN;compared=0;
    if numel(messages)==1
        try
            recovered=accel_pack_message(messages{1});
            errors=nnz(recovered(:)~=d.sourceBits(:,k));compared=72;
        catch
        end
    end
    first=offset+r.sync.rawStart; idx=first+(0:c.frameSamples-1);
    frame=double(accel_read_iq(reader,first,c.frameSamples)).*exp(-2i*pi*(c.syncPhysicalHz+r.sync.physicalCfoHz)*(idx'-1)/c.physicalFs);
    spectral{k}=accel_spectral_snr(frame,d.sourceBits(:,k));
    snr=spectral{k}.snr2500Db;
    rows(k,:)={k,d.texts{k},strjoin(messages,' | '),correct,missing,wrong,compared,errors,errors/compared, ...
        r.officialSnr2500Db,snr,r.sync.physicalStartSeconds,r.sync.physicalCfoHz,r.wav.silentPcmBlocksFilled};
    decoded{k}=r;
    if ~isempty(statusFile)
        sf=fopen(statusFile,'w');if sf>=0,fprintf(sf,'射频已停止；官方解码 %d / %d 帧，正在逐帧核对消息和 BER。',k,count);fclose(sf);end
    end
    clear window frame idx;
    fprintf('%s frame %d/%d spectral SNR2500=%.3f official=%.0f correct=%d missing=%d\n',d.record.tag,k,count,snr,r.officialSnr2500Db,correct,missing);
end
T=cell2table(rows,'VariableNames',{'Frame','Message','RxMessage','Correct','Missing','Wrong','ComparedBits','BitErrors','BER', ...
    'OfficialSnr2500Db','InputSnr2500Db','PhysicalStartSeconds','PhysicalCfoHz','SilentPcmBlocksFilled'});
writetable(T,fullfile(folder,'official_results.csv'));
n0=mean(cellfun(@(m)m.noisePsdPhysical,spectral));
save(fullfile(folder,'analysis.mat'),'T','decoded','spectral','n0');
result=struct('tag',d.record.tag,'mode',d.record.mode,'frames',count,'transportValid',d.record.transportValid, ...
    'correct',sum(T.Correct),'missing',sum(T.Missing),'wrong',sum(T.Wrong), ...
    'comparedBits',sum(T.ComparedBits),'bitErrors',sum(T.BitErrors,'omitnan'), ...
    'BERAmongComparedBits',sum(T.BitErrors,'omitnan')/sum(T.ComparedBits), ...
    'frameFailureRate',mean(~T.Correct),'distinctMessages',numel(unique(d.texts)), ...
    'transmittedMessageFieldBits',72*count,'averagingEnabled',false, ...
    'meets5000ComparedBits',sum(T.ComparedBits)>=5000 && d.record.transportValid,'comparedBitCoverage',sum(T.ComparedBits)/(72*count), ...
    'inputSnr2500Min',min(T.InputSnr2500Db),'inputSnr2500Max',max(T.InputSnr2500Db), ...
    'officialSnrAvailableFrames',sum(isfinite(T.OfficialSnr2500Db)), ...
    'snrReferenceBandwidthHz',2500,'snrMethod','active_frame_spectral_2500_v1','usesQuietTime',false, ...
    'measurementCaution','Known-tone frequency-domain metrology requires reliable timing/CFO. Missing BER is undefined.', ...
    'populationBerBelowOnePerThousandEstablished',false);
fid=fopen(fullfile(folder,'result.json'),'w'); fprintf(fid,'%s',jsonencode(result,PrettyPrint=true)); fclose(fid);
average=struct('applicable',false,'averagedDecodeVerified',false,'largestVerifiedAverageCount',0, ...
    'expectedMessage','','detail','单帧或不同消息独立传输；不做重复帧平均。','output','');
fid=fopen(fullfile(folder,'official_average.json'),'w');fprintf(fid,'%s',jsonencode(average,PrettyPrint=true));fclose(fid);
end
