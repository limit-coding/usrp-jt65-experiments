function m=accel_sync_metrics(frame)
% Engineering contrast score at the selected candidate, not calibrated Pfa.
% At the sync frequency, data slots estimate noise; signal slots add signal.
c=accel_config; y=reshape(double(frame),c.symbolSamples,126);
e=abs(mean(y,1)).^2; noise=max(mean(e(c.data)),realmin);
score=(sum(e(c.sync))-sum(e(c.data)))/(sqrt(126)*noise);
m=struct('score',score,'threshold',6,'candidatePassed',score>=6, ...
    'definition','(sum sync-tone energy in 63 sync slots - sum in 63 data slots)/(sqrt(126)*mean data-slot energy)', ...
    'thresholdBasis','Fixed engineering threshold 6; not a calibrated false-alarm probability; official correct message confirms acquisition', ...
    'slotSyncEnergy',e);
end
