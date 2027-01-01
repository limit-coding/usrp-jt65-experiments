function accel_prepare_tx(path,plan,amplitude)
c=accel_config; fid=fopen(path,'w','ieee-le');assert(fid>=0,'Cannot create TX spool');
clean=onCleanup(@()fclose(fid));
accel_write_iq(fid,complex(zeros(plan.leadSamples,1,'single')));
for k=1:plan.frames
    frame=amplitude*accel_wave(plan.texts{k});
    accel_write_iq(fid,frame);clear frame;
end
tail=plan.captureSamples-plan.leadSamples-plan.frames*c.frameSamples;
accel_write_iq(fid,complex(zeros(tail,1,'single')));
end
