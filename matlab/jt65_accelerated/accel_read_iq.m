function iq=accel_read_iq(reader,first,count)
assert(first>=1 && count>=1 && fix(first)==first && fix(count)==count && first+count-1<=reader.sampleCount,'IQ read out of range');
if strcmp(reader.kind,'binary')
    fid=fopen(reader.path,'r','ieee-le');assert(fid>=0,'Cannot open IQ');clean=onCleanup(@()fclose(fid));
    assert(fseek(fid,8*(first-1),'bof')==0,'IQ seek failed');
    [pairs,n]=fread(fid,[2,count],'*single');assert(n==2*count,'Truncated IQ');
    iq=complex(pairs(1,:).',pairs(2,:).');
else
    m=reader.handle;iq=m.raw(first:first+count-1,1);
end
end
