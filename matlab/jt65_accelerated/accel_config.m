function c=accel_config
% JT65B protocol constants (sync sequence, RS generator) — merged from the former jt65_config.
% Official normal-message JT65B parameters. Processing rate is a convenience.
c.fs=11025/8; c.L=512; c.m=2; c.baud=11025/4096;
c.frameSeconds=126/c.baud; c.snrBandwidth=2500;
c.sequence=[1,0,0,1,1,0,0,0,1,1,1,1,1,1,0,1,0,1,0,0,0,1,0,1,1,0,0,1,0,0,...
0,1,1,1,0,0,1,1,1,1,0,1,1,0,1,1,1,1,0,0,0,1,1,0,1,0,1,0,1,1,...
0,0,1,1,0,1,0,1,0,1,0,0,1,0,0,0,0,0,0,1,1,0,0,0,0,0,0,0,1,1,...
0,1,0,0,1,0,1,1,0,1,0,1,0,1,0,0,1,1,0,0,1,0,0,1,0,0,0,0,1,1,...
1,1,1,1,1,1]';
c.sync=find(c.sequence==1); c.data=find(c.sequence==0);
assert(numel(c.sequence)==126 && numel(c.sync)==63 && numel(c.data)==63);
c.searchStartSeconds=[0 3]; c.searchCfoHz=[-40 40]; c.syncThreshold=6;
g=rsgenpoly(63,12,67,3); c.generator=double(g.x);
c.primitive=[1 0 0 0 0 1 1];
% Accelerated short-frame parameters.
c.physicalFs=204800; c.virtualFs=11025; c.symbolSamples=4096;
c.frameSamples=126*c.symbolSamples; c.scale=c.physicalFs/c.virtualFs;
c.physicalFrameSeconds=c.frameSamples/c.physicalFs;
c.virtualFrameSeconds=c.frameSamples/c.virtualFs;
c.referenceBandwidthPhysical=2500*c.scale;
c.syncVirtualHz=1270.5; c.syncPhysicalHz=c.syncVirtualHz*c.scale;
c.toneSpacingPhysical=2*c.physicalFs/c.symbolSamples;
c.masterClock=30.72e6; c.rateFactor=150; c.chunk=4096;
% Wiring: RF A TX/RX transmits (ch1), RF B RX2 receives (ch2).
c.txChannel=1; c.rxChannel=2;
assert(c.masterClock/c.rateFactor==c.physicalFs && c.frameSamples==516096);
end
