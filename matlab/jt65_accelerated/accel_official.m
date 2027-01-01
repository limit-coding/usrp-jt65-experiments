function result=accel_official(wavPath,workDir)
% Physical CFO has already been removed; audio sync is fixed at 1512.34 Hz.
exe=getenv('JT65_JT9');
if isempty(exe), exe='jt9'; end
if ~exist(workDir,'dir'), mkdir(workDir); end
if ispc
    quote=@(value) ['"' char(value) '"'];
else
    apostrophe=char(39);
    quote=@(value) [apostrophe strrep(char(value),apostrophe,char([39 34 39 34 39])) apostrophe];
end
cmd=sprintf('%s -6 -b B -d 3 -X 32 -c b -x b -f 1512 -F 5 -L 1505 -H 1520 -a %s -t %s %s', ...
    quote(exe),quote(workDir),quote(workDir),quote(wavPath));
[status,output]=system(cmd);
result=struct('exitStatus',status,'command',cmd,'output',output,'apPassesEnabled',false, ...
    'separateProcessPerFrame',true,'audioSyncHz',1512.34,'searchToleranceHz',5);
end
