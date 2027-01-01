function plan=accel_test_plan(mode,message,seed)
% A demonstration sends one message; performance sends 15 or 70 distinct messages.
if nargin<1,mode='single';end
if nargin<2,message='HELLO';end
if nargin<3,seed=mod(floor(posixtime(datetime('now'))*1000),2^32-1);end
c=accel_config;
switch mode
    case 'single'
        [~,~,canonical]=accel_pack_message(message); texts={canonical};
    case {'distinct','distinct70'}
        count=15;if strcmp(mode,'distinct70'),count=70;end
        stream=RandStream('mt19937ar','Seed',seed);
        alphabet='ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'; texts=cell(count,1);
        for k=1:count
            while true
                candidate=alphabet(randi(stream,numel(alphabet),1,13));
                if ~any(strcmp(texts(1:k-1),candidate)),break;end
            end
            texts{k}=candidate;
        end
    otherwise
        error('Choose single, distinct or distinct70; repeat averaging is historical only.');
end
count=numel(texts); bits=zeros(72,count);
for k=1:count,bits(:,k)=accel_pack_message(texts{k});end
lead=15*c.chunk; streamChunk=10*c.chunk;
% Retain at least 1.5 s trailing reception and complete streaming blocks.
N=ceil((lead+count*c.frameSamples+75*c.chunk)/streamChunk)*streamChunk;
plan=struct('mode',mode,'texts',{texts},'sourceBits',bits,'seed',seed, ...
    'frames',count,'leadSamples',lead,'streamChunk',streamChunk,'captureSamples',N, ...
    'activeSeconds',count*c.physicalFrameSeconds,'captureSeconds',N/c.physicalFs, ...
    'payloadFieldBitsSent',72*count,'distinctMessages',numel(unique(texts)), ...
    'averagingEnabled',false);
end
