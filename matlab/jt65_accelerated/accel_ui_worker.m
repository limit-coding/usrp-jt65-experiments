function accel_ui_worker(jobFile)
% UI work is isolated from radio streaming. Opening the app never transmits.
d=load(jobFile,'job'); job=d.job;
root=fileparts(fileparts(fileparts(mfilename('fullpath'))));
maxNumCompThreads(1);
try
    switch job.action
        case 'rf'
            assert(isfield(job,'mode') && isfield(job,'message'), ...
                '界面已升级，请关闭旧窗口并重新运行 launch_jt65_app.m。本次没有启动射频。');
            plan=accel_test_plan(job.mode,job.message);
            status(job.folder,sprintf('正在收发 %d 帧（%s）；采集结束即释放 USRP。',plan.frames,job.mode));
            opts=struct; if isfield(job,'amplitude'), opts.amplitude=job.amplitude; end
            r=accel_capture_batch(job.outputRoot,job.tag,job.gain,job.mode,job.message,fullfile(job.folder,'status.txt'),opts);
            if ~r.transportValid
                status(job.folder,'采集有异常；射频已停止，继续生成诊断结果，本组不计入有效性能成绩。');
            end
            folder=fullfile(job.outputRoot,job.tag);
            status(job.folder,'射频已停止，正在逐帧调用官方解码器。');
            accel_analyze_batch(folder,fullfile(job.folder,'status.txt'));
            status(job.folder,'射频已停止，正在保存评分所需的 SNR/BER 表与波形、频谱、瀑布图。');
            accel_export_rubric(folder);
            result=struct('action','rf','folder',folder,'transportValid',r.transportValid);
        case 'export'
            status(job.folder,'正在从已有 IQ 生成评分材料；不会发射。');
            accel_export_rubric(job.sourceFolder);
            result=struct('action','export','folder',job.sourceFolder);
        case 'preflight'
            folder=fullfile(job.folder,'simulation');
            status(job.folder,'正在验证 6 条仿真：2 条无噪声、4 条 −18 dB；不会启动射频。');
            r=run_accel_preflight(folder);
            result=struct('action','preflight','folder',folder,'passed',r.allCorrect && r.frameSamplesUnchanged);
        case 'inspect'
            % No-signal smoke check for the exact UI subprocess path.
            c=accel_config;
            assert(c.frameSamples==516096 && c.physicalFrameSeconds==2.52);
            result=struct('action','inspect','folder',job.folder,'passed',true);
        otherwise
            error('Unsupported action');
    end
    save(fullfile(job.folder,'done.mat'),'result');
catch ME
    fid=fopen(fullfile(job.folder,'error.txt'),'w');
    fprintf(fid,'%s',getReport(ME,'extended','hyperlinks','off')); fclose(fid);
    rethrow(ME);
end
end
function status(folder,message)
fid=fopen(fullfile(folder,'status.txt'),'w'); fprintf(fid,'%s',message); fclose(fid);
end
