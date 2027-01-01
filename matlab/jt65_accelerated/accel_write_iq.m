function accel_write_iq(fid,iq)
% Little-endian float32 pairs I,Q; at most one frame/block in memory.
iq=single(iq(:)); pairs=[real(iq).';imag(iq).'];
n=fwrite(fid,pairs,'single');
assert(n==2*numel(iq),'Incomplete IQ disk write; recording is not valid');
end
