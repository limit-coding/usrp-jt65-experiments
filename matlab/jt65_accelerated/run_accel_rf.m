function run_accel_rf(outDir,gain,mode,message,opts)
if nargin<1, outDir='outputs/jt65_accelerated_20261027'; end
if nargin<2, gain=24; end
if nargin<3,mode='single';end
if nargin<4,message='HELLO';end
if nargin<5,opts=struct;end % amplitude / txOffsetHz / extraLeadSeconds, see accel_capture_batch
gate=jsondecode(fileread(fullfile(outDir,'preflight_v3','preflight.json')));
assert(gate.allCorrect && gate.frameSamplesUnchanged,'Short simulation screening failed');
% One explicit run = one group. TX gain is not measured SNR.
maxNumCompThreads(1);
tag=['rf_manual_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))];
folder=fullfile(outDir,tag);
r=accel_capture_batch(outDir,tag,gain,mode,message,'',opts);
assert(r.transportValid,'RF data discontinuity: preserve capture and stop');
accel_analyze_batch(folder);
accel_export_rubric(folder);
end
