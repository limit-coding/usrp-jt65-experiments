function [bits,kind,canonical] = accel_pack_message(message)
%ACCEL_PACK_MESSAGE Standard JT65 72-bit source coding (Type 1 or free text).
% The 42-character free-text alphabet and Type 1 callsign/grid layout follow
% WSJT's packjt.f90. Unsupported special prefix/suffix forms are rejected.
message=upper(strtrim(char(message)));
assert(~isempty(message),'JT65 消息不能为空。');
assert(all(double(message)>=32 & double(message)<=126),'JT65 消息只能使用 ASCII 字符。');
parts=regexp(message,'\s+','split');
kind='free-text';
if numel(parts)==2 || numel(parts)==3
    [a,ok1]=packCall(parts{1}); [b,ok2]=packCall(parts{2});
    grid=''; if numel(parts)==3, grid=parts{3}; end
    [c,ok3]=packGrid(grid);
    if ok1 && ok2 && ok3
        kind='type-1';
        canonical=strjoin(parts,' ');
        bits=[numberBits(a,28);numberBits(b,28);numberBits(c,16)];
        return
    end
end
alphabet='0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ +-./?';
assert(numel(message)<=13 && all(ismember(message,alphabet)), ...
    '标准 JT65 自由文本最多 13 字符，可用字符为 A-Z、0-9、空格及 + - . / ?；标准呼号消息格式为「呼号 呼号 网格」。');
canonical=message;
padded=[message repmat(' ',1,13-numel(message))];
v=zeros(1,3); ranges={1:5,6:10,11:13};
for k=1:3
    for ch=padded(ranges{k})
        v(k)=42*v(k)+find(alphabet==ch,1)-1;
    end
end
nc1=2*v(1)+bitget(v(3),16);
nc2=2*v(2)+bitget(v(3),17);
ng=32768+bitand(v(3),32767);
bits=[numberBits(nc1,28);numberBits(nc2,28);numberBits(ng,16)];
end

function [n,ok]=packCall(call)
n=0; ok=true;
base=37*36*10*27^3;
if strcmp(call,'CQ'), n=base+1; return; end
if strcmp(call,'QRZ'), n=base+2; return; end
if strcmp(call,'DE'), n=267796945; return; end
if numel(call)>6 || numel(call)<3, ok=false; return; end
if numel(call)>=3 && isstrprop(call(3),'digit')
    t=[call repmat(' ',1,6-numel(call))];
elseif numel(call)<=5 && isstrprop(call(2),'digit')
    t=[' ' call repmat(' ',1,5-numel(call))];
else
    ok=false; return
end
if ~ismember(t(1),' 0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ') || ...
        ~ismember(t(2),'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ') || ...
        ~isstrprop(t(3),'digit') || ...
        ~all(ismember(t(4:6),' ABCDEFGHIJKLMNOPQRSTUVWXYZ'))
    ok=false; return
end
n=callDigit(t(1)); n=36*n+callDigit(t(2));
n=10*n+callDigit(t(3));
for k=4:6, n=27*n+callDigit(t(k))-10; end
ok=n<base;
end

function d=callDigit(ch)
if ch==' ', d=36;
elseif ch>='0' && ch<='9', d=double(ch)-double('0');
else, d=double(ch)-double('A')+10;
end
end

function [n,ok]=packGrid(grid)
n=0; ok=true;
if isempty(grid), n=32401;
elseif numel(grid)==4 && all(grid(1:2)>='A' & grid(1:2)<='R') && ...
        all(isstrprop(grid(3:4),'digit'))
    lon=10*(double(grid(1))-double('A'))+double(grid(3))-double('0');
    lat=10*(double(grid(2))-double('A'))+double(grid(4))-double('0');
    n=180*(179-lon)+lat; % WSJT grid2deg 使用西经，网格经度编号倒序。
elseif strcmp(grid,'-01') || strcmp(grid,'R-01')
    n=32402+30*startsWith(grid,'R');
elseif strcmp(grid,'RO'), n=32462;
elseif strcmp(grid,'RRR'), n=32463;
elseif strcmp(grid,'73'), n=32464;
elseif ~isempty(regexp(grid,'^-([0-2][0-9]|30)$','once'))
    value=str2double(grid(2:end)); ok=value>=1 && value<=30; n=32401+value;
elseif ~isempty(regexp(grid,'^R-([0-2][0-9]|30)$','once'))
    value=str2double(grid(3:end)); ok=value>=1 && value<=30; n=32431+value;
else
    ok=false;
end
end

function bits=numberBits(n,width)
bits=double(dec2bin(n,width).'-'0');
end
