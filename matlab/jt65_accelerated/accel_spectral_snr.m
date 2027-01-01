function m=accel_spectral_snr(frame,sourceBits)
% Fixed method: effective frame only, two-sided complex PSD, virtual 2500 Hz.
% frame has physical timing/CFO and the nominal sync carrier removed.
% Known TX symbols identify tone bins for metrology, never for decoding.
c=accel_config; L=c.symbolSamples; fs=c.virtualFs; df=fs/L;
assert(numel(frame)==c.frameSamples && numel(sourceBits)==72);
source=reshape(sourceBits,6,[]).'*[32;16;8;4;2;1];
tones=zeros(126,1); tones(c.data)=accel_encode(source)+2;
bins=(-L/2:L/2-1)'; frequencies=bins*df;
window=hann(L,'periodic'); y=reshape(double(frame),L,126);
F=fftshift(fft(y.*window,[],1),1);
P=abs(F).^2/(fs*sum(window.^2)); % complex, two-sided PSD
band=abs(frequencies)<1250;
% Exclude the expected tone and four bins on either side in each symbol.
% All noise samples come from this same active symbol and reference band.
noiseMask=band & abs(bins-2*tones.')>4;
n0=sum(P.*noiseMask,1)./sum(noiseMask,1);
toneIndex=L/2+1+2*tones;
peak=P(sub2ind(size(P),toneIndex.',1:126));
enbw=fs*sum(window.^2)/sum(window)^2;
signalPower=mean((peak-n0)*enbw);
noisePsd=mean(n0); noisePower=noisePsd*2500;
snr=NaN;if signalPower>0 && noisePower>0,snr=10*log10(signalPower/noisePower);end
m=struct('snr2500Db',snr,'signalPower',signalPower,'noisePower2500',noisePower, ...
    'noisePsdVirtual',noisePsd,'noisePsdPhysical',noisePsd/c.scale, ...
    'referenceBandwidthVirtualHz',2500,'referenceBandwidthPhysicalHz',2500*c.scale, ...
    'enbwVirtualHz',enbw,'noiseBinsPerSymbol',min(sum(noiseMask,1)), ...
    'method','active_frame_spectral_2500_v1','usesQuietTime',false, ...
    'formula','10log10(Ps/(N0_virtual*2500)); two-sided complex PSD, Hann ENBW corrected, known-tone metrology', ...
    'caution','Requires reliable timing/CFO; finite-sample estimate, not a decoder sensitivity certificate');
end
