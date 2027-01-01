% Open verified results only. RF starts only from the explicit test button.
addpath(fileparts(mfilename('fullpath')));
if exist('jt65App','var') && isvalid(jt65App), delete(jt65App); end
clear jt65App AccelLabApp; % Reload the updated UI after closing its previous instance.
jt65App=AccelLabApp;
