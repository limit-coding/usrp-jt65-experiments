function [wave,message,bits]=accel_wave(textMessage)
% Generate exactly the original 516096 samples; NEVER resample for RF.
c=accel_config; [bits,~,textMessage]=accel_pack_message(textMessage); %#ok<ASGLU>
message=double(reshape(bits,6,[]).'*[32;16;8;4;2;1]);
gray=accel_encode(message); tones=zeros(126,1); tones(c.data)=gray+2;
frequencies=c.syncVirtualHz+2*c.virtualFs/c.symbolSamples*tones;
phase=0; wave=complex(zeros(c.frameSamples,1,'single'));
t=(0:c.symbolSamples-1)'/c.virtualFs;
for j=1:126
    wave((j-1)*c.symbolSamples+(1:c.symbolSamples))=single(exp(1i*(phase+2*pi*frequencies(j)*t)));
    phase=mod(phase+2*pi*frequencies(j)*c.symbolSamples/c.virtualFs,2*pi);
end
assert(numel(wave)==516096);
end
