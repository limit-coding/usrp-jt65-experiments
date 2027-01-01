function r=accel_decode(raw,wavPath,workDir,maxCandidates)
% Try the strongest sync candidate first. Only if the official decoder
% outputs nothing, try the next candidates (default up to 5). jt9 keeps its
% own acceptance thresholds, so a wrong candidate normally decodes nothing.
if nargin<4, maxCandidates=5; end
for rank=1:maxCandidates
    s=accel_sync(raw,rank); meta=accel_to_wav(s.frame,wavPath,s.audioContext);
    meta.contextLeadingPaddingSamples=s.contextLeadingPaddingSamples;
    meta.contextTrailingPaddingSamples=s.contextTrailingPaddingSamples;
    o=accel_official(wavPath,workDir);
    assert(o.exitStatus==0,'Official decoder process failed');
    % The JT65 S/N printed by WSJT-X is its own integer estimate in a 2500 Hz
    % reference bandwidth. It is a decoder output, never an input to decoding.
    lines=regexp(o.output,'(?m)^\d{4}\s+(-?\d+)\s+[-+]?\d+(?:\.\d+)?\s+\d+\s+#\S*\s+([^\r\n]+)','tokens');
    if ~isempty(lines), break; end
end
s.candidatesTried=rank;
messages=cellfun(@(a)strtrim(a{2}),lines,'UniformOutput',false);
officialSnrDb=NaN;
if numel(lines)==1, officialSnrDb=str2double(lines{1}{1}); end
r=struct('sync',rmfield(s,{'frame','audioContext'}),'wav',meta,'official',o, ...
    'messages',{messages},'officialSnr2500Db',officialSnrDb);
end
