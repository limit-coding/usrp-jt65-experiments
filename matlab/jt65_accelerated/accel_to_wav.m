function meta=accel_to_wav(frame,path,context)
% Same IQ samples reinterpreted at 11025 Hz, then audio format conversion.
c=accel_config; assert(numel(frame)==516096);
padded=complex(zeros(60*c.virtualFs,1));
padded(c.virtualFs+(1:numel(frame)))=double(frame(:));
if nargin>=3
    assert(numel(context)==numel(padded)); padded=double(context(:));
    assert(isequal(padded(c.virtualFs+(1:numel(frame))),double(frame(:))));
end
% Remove image-band noise BEFORE real conversion. Preserve signal and local N0.
b=fir1(256,1250/(c.virtualFs/2),kaiser(257,8)); delay=128;
filtered=filter(b,1,[padded;zeros(delay,1)]); filtered=filtered(delay+(1:numel(padded)));
audioIQ=resample(filtered,160,147);
audioSyncHz=1512.34;
audio=real(audioIQ.*exp(2i*pi*audioSyncHz*(0:numel(audioIQ)-1)'/12000));
peak=max(abs(audio));scale=1;if peak>0,scale=.90/peak;end
audio=audio*scale;
% WSJT-X baddata rejects ANY all-zero 100-ms block in its first 49 s.
% Outside the received payload only, give zero context a one-LSB DC floor
% for this input-format requirement. Never fill silence inside the payload.
silentPcmBlocksFilled=0;
payloadFirst=12000+1;payloadLast=round((1+numel(frame)/c.virtualFs)*12000);
for j=1:490
    idx=(j-1)*1200+(1:1200);
    outsidePayload=idx(end)<payloadFirst || idx(1)>payloadLast;
    if outsidePayload && all(abs(audio(idx))<.5/32768)
        audio(idx)=1/32768; silentPcmBlocksFilled=silentPcmBlocksFilled+1;
    end
end
audiowrite(path,audio,12000,'BitsPerSample',16);
meta=struct('inputSamples',numel(frame),'inputVirtualFs',c.virtualFs, ...
    'virtualFrameSeconds',numel(frame)/c.virtualFs,'outputFs',12000, ...
    'channels',1,'bitsPerSample',16,'audioScale',scale,'audioSyncHz',audioSyncHz,'virtualStartSeconds',1, ...
    'virtualFileSeconds',60,'rfResamplingPerformed',false,'silentPcmBlocksFilled',silentPcmBlocksFilled);
end
