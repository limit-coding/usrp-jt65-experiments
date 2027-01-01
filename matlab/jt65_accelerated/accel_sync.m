function s=accel_sync(raw,rank)
% Synchronization ONLY, in physical seconds/Hz. No message or RS decoder.
% rank=1 (default) is the strongest time/frequency peak. rank=k returns the
% k-th strongest peak after suppressing the neighbourhoods of stronger ones,
% like WSJT-X sync65 keeping several candidates instead of only one.
if nargin<2, rank=1; end
c=accel_config; fs=c.physicalFs/8; L=512; hop=64; nfft=2048;
raw=double(raw(:)); physicalIndex=(0:numel(raw)-1)';
mixed=raw.*exp(-2i*pi*c.syncPhysicalHz*physicalIndex/c.physicalFs);
x=resample(mixed,1,8); % Timing-preserving anti-alias analysis copy.
starts=1:hop:numel(x)-L+1;
F=fft(x((0:L-1)'+starts),nfft,1);
bins=ceil(-800*nfft/fs):floor(800*nfft/fs);
P=abs(F(mod(bins,nfft)+1,:)).^2; clear F;
candidates=1:min(size(P,2)-125*8,1+floor(1.0*fs/hop));
assert(~isempty(candidates),'Capture is shorter than one accelerated frame');
score=zeros(numel(bins),numel(candidates));
for j=1:126, score=score+(2*c.sequence(j)-1)*P(:,candidates+(j-1)*8); end
binHz=fs/nfft; slotCols=L/hop;
for k=1:rank
    [~,best]=max(score(:)); [r,col]=ind2sub(size(score),best);
    if k<rank
        rows=max(1,r-round(60/binHz)):min(size(score,1),r+round(60/binHz));
        cols=max(1,col-2*slotCols):min(size(score,2),col+2*slotCols);
        score(rows,cols)=-Inf;
    end
end
start=starts(candidates(col)); cfo=bins(r)*fs/nfft;
for iter=1:2
    trial=max(1,start-hop):2:min(numel(x)-126*L+1,start+hop);
    val=zeros(size(trial)); ref=exp(-2i*pi*cfo*(0:L-1)'/fs);
    for k=1:numel(trial)
        y=reshape(x(trial(k)+(0:126*L-1)),L,126);
        val(k)=abs(sum(y.*ref,1)).^2*(2*c.sequence-1);
    end
    [~,b]=max(val); start=trial(b);
    y=reshape(x(start+(0:126*L-1)),L,126);
    sb=round((cfo+[-20 20])*16*L/fs); fineBins=(sb(1)-1):(sb(2)+1);
    spectrum=abs(exp(-2i*pi*fineBins(:)*(0:L-1)/(16*L))*y).^2*(2*c.sequence-1);
    [~,b]=max(spectrum(2:end-1)); b=b+1;
    v=spectrum(b+(-1:1)); delta=.5*(v(1)-v(3))/(v(1)-2*v(2)+v(3));
    delta=max(-.5,min(.5,delta)); cfo=(fineBins(b)+delta)*fs/(16*L);
end
rawStart=8*(start-1)+1;

assert(rawStart+c.frameSamples-1<=numel(raw));
% Correct physical CFO and nominal physical sync carrier on ORIGINAL samples.
indices=rawStart+(0:c.frameSamples-1);
frame=mixed(indices).*exp(-2i*pi*cfo*(indices'-1)/c.physicalFs);
contextStart=rawStart-c.virtualFs;
contextIndices=contextStart+(0:60*c.virtualFs-1);
% A weak candidate can lie at the analysis-window edge. Missing WAV lead/
% tail context must not abort the batch. Pad OUTSIDE the received payload
% only, keep all 516096 payload samples unchanged, and record the padding.
available=contextIndices>=1 & contextIndices<=numel(raw);
audioContext=complex(zeros(numel(contextIndices),1));
present=contextIndices(available);
audioContext(available)=mixed(present).*exp(-2i*pi*cfo*(present'-1)/c.physicalFs);
assert(isequal(audioContext(c.virtualFs+(1:c.frameSamples)),frame), ...
    'Virtual audio padding must never change received frame samples');
s=struct('candidateRank',rank,'rawStart',rawStart,'physicalStartSeconds',(rawStart-1)/c.physicalFs, ...
    'physicalCfoHz',cfo,'virtualCfoHz',cfo/c.scale,'frame',frame,'audioContext',audioContext, ...
    'physicalFs',c.physicalFs,'virtualFs',c.virtualFs,'sampleCount',numel(frame));
s.detection=accel_sync_metrics(frame);
s.contextLeadingPaddingSamples=nnz(contextIndices<1);
s.contextTrailingPaddingSamples=nnz(contextIndices>numel(raw));
s.contextPaddingMeaning='Zero padding outside the complete received frame for WAV formatting only; excluded from SNR and BER';
end
