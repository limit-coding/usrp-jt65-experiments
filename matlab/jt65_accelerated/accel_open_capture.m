function [d,reader]=accel_open_capture(folder)
% Load only small metadata. Support old v7.3 MAT IQ and new binary IQ.
path=fullfile(folder,'capture.mat');
vars=whos('-file',path);names={vars.name};
keep=intersect(names,{'c','record','texts','sourceBits','over','under','lengths','timestamps','plan'});
d=load(path,keep{:});
if isfield(d.record,'rawFile')
    reader=struct('kind','binary','path',fullfile(folder,d.record.rawFile),'sampleCount',d.record.rawSamplesWritten);
    info=dir(reader.path);assert(~isempty(info) && info.bytes==8*reader.sampleCount,'IQ file length mismatch');
else
    assert(ismember('raw',names),'No IQ in capture');
    reader=struct('kind','mat','handle',matfile(path),'sampleCount',prod(vars(strcmp(names,'raw')).size));
end
end
