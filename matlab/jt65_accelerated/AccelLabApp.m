classdef AccelLabApp < matlab.apps.AppBase
    % All visible results come from saved measurements; no automatic RF.
    % Two live modes: 1-frame message demo, and the 70-frame / 5040-bit BER acceptance.
    properties (Access=public)
        UIFigure
        BatchField
        GainField
        AmpField
        ModeField
        MessageField
        PlanLabel
        RunButton
        VerifyButton
        StatusLabel
        SummaryLabel
        OverviewTable
        FrameTable
        ResultsTab
        EvidenceArea
        SnrAxes
        DecodeAxes
        TimingAxes
        CfoAxes
        CardTitles
        CardValues
        CardNotes
        DemoTx
        DemoRx
        DemoArrow
        DemoVerdict
        DemoCaption
        RubricImages
        SymbolTable
        QualityArea
        LastFolder=''
    end
    properties (Access=private)
        Root
        OutputRoot
        Process=[]
        PollTimer=[]
        JobFolder=''
        Busy=false
    end
    properties (Constant, Access=private)
        Navy=[0.07 0.13 0.23]
        Teal=[0 .46 .49]
        Bg=[.945 .955 .97]
        Muted=[.42 .47 .54]
        Good=[.13 .55 .33]
        Bad=[.75 .22 .2]
        Warn=[.8 .5 .1]
        % Live presets. Acceptance amplitude 0.004 at TX 0 dB measured -19.7 dB on 2026-11-02.
        DemoGain=24
        DemoAmp=0.1
        AcceptGain=0
        AcceptAmp=0.004
    end
    methods
        function app=AccelLabApp(varargin)
            p=inputParser; addParameter(p,'Visible','on'); parse(p,varargin{:});
            app.Root=fileparts(fileparts(fileparts(mfilename('fullpath'))));
            app.OutputRoot=fullfile(app.Root,'outputs','jt65_accelerated_20261027');
            app.createComponents(p.Results.Visible);
            registerApp(app,app.UIFigure);
            app.updateMode();
            app.refreshResults('');
            if nargout==0, clear app; end
        end
        function refreshResults(app,selected)
            if nargin<2, selected=app.LastFolder; end
            % Only RF A -> RF B records (rxChannel = 2); older ch1 records are kept on disk but hidden.
            dirs=[dir(fullfile(app.OutputRoot,'rf_*'));dir(fullfile(app.OutputRoot,'rfb*'))];
            captureTimes=[dirs.datenum];
            for j=1:numel(dirs)
                stamp=dir(fullfile(dirs(j).folder,dirs(j).name,'capture.json'));
                if ~isempty(stamp),captureTimes(j)=stamp.datenum;end
            end
            [~,order]=sort(captureTimes);dirs=dirs(order);
            labels={}; paths={}; rows=cell(0,8);
            for k=1:numel(dirs)
                folder=fullfile(dirs(k).folder,dirs(k).name);
                if ~isfile(fullfile(folder,'result.json')) || ~isfile(fullfile(folder,'capture.json')), continue; end
                c=jsondecode(fileread(fullfile(folder,'capture.json')));
                if ~isfield(c,'rxChannel') || c.rxChannel~=2, continue; end
                if ~any(strcmp(c.mode,{'single','distinct','distinct70'})), continue; end
                r=jsondecode(fileread(fullfile(folder,'result.json')));
                m=app.metrics(folder,c,r);
                quality='连续';if ~c.transportValid,quality='无效';end
                amp=0.1; if isfield(c,'txAmplitude'), amp=c.txAmplitude; end
                rows(end+1,:)={app.modeName(c.mode),c.txGainDb,amp,m.snrText,sprintf('%d/%d',m.correct,m.frames), ...
                    sprintf('%d/%d',m.e2eErrors,m.bits),quality,dirs(k).name}; %#ok<AGROW>
                paths{end+1}=folder; %#ok<AGROW>
                labels{end+1}=sprintf('%s · %s · %s · %d/%d',app.modeName(c.mode),m.snrText,app.shortTime(dirs(k).name),m.correct,m.frames); %#ok<AGROW>
            end
            app.OverviewTable.Data=flipud(rows);
            if isempty(paths), return; end
            app.BatchField.Items=fliplr(labels); app.BatchField.ItemsData=fliplr(paths);
            if any(strcmp(paths,selected)), app.BatchField.Value=selected; else, app.BatchField.Value=paths{end}; end
            app.showBatch();
        end
        function showBatch(app)
            folder=app.BatchField.Value; app.LastFolder=folder;
            t=readtable(fullfile(folder,'official_results.csv'));
            r=jsondecode(fileread(fullfile(folder,'result.json')));
            capture=jsondecode(fileread(fullfile(folder,'capture.json')));
            exported=fullfile(folder,'rubric_export');
            m=app.metrics(folder,capture,r);
            p=table();
            if isfile(fullfile(exported,'snr_ber_per_frame.csv'))
                p=readtable(fullfile(exported,'snr_ber_per_frame.csv'),'TextType','string');
            end
            % ---------------- cards ----------------
            app.CardValues{1}.Text=m.snrText;
            app.CardNotes{1}.Text='有效帧内频谱 · 2500 Hz 参考带宽';
            app.CardValues{2}.Text=sprintf('%d / %d',m.correct,m.frames);
            app.CardNotes{2}.Text=sprintf('未解出 %d · 错消息 %d',m.missing,m.wrong);
            app.CardValues{3}.Text=sprintf('%d / %d',m.e2eErrors,m.bits);
            app.CardNotes{3}.Text='错误位 / 发送位（未解出帧全计错）';
            if m.e2eErrors==0
                app.CardValues{4}.Text=sprintf('0  (< %.1e)',m.upper);
            else
                app.CardValues{4}.Text=sprintf('%.2e',m.ber);
            end
            app.CardNotes{4}.Text=sprintf('95%% 置信上限 %.1e', m.upper);
            % ---------------- demo banner ----------------
            if strcmp(capture.mode,'single')
                tx=''; rx='';
                if height(p)>0
                    tx=char(p.TxMessage(1));
                    if ~ismissing(p.RxMessage(1)), rx=char(p.RxMessage(1)); end
                end
                if isempty(rx) || m.correct+m.wrong==0, rx='（未解出）'; end
                app.DemoTx.Text=tx; app.DemoRx.Text=rx; app.DemoArrow.Text='→';
                ok=m.correct==1 && capture.transportValid;
                app.DemoCaption.Text=sprintf('单帧演示：发送 1 帧（物理 2.52 s），RF A 发射 → 空口 → RF B 接收 → 同步 → 官方 JT65B 译码。输入 SNR %s。',m.snrText);
                app.setVerdict(ok,'收到的消息与发送一致','未能正确恢复');
            else
                app.DemoTx.Text=sprintf('%d 条随机消息',m.frames);
                app.DemoRx.Text=sprintf('%d 条正确',m.correct); app.DemoArrow.Text='→';
                pass=m.bits>=5000 && m.upper<=1e-3 && capture.transportValid;
                app.DemoCaption.Text=sprintf(['%d 位验收：%d 条不同随机消息 × 72 位。错误 %d 位，BER = %s，95%% 置信上限 %.1e；' ...
                    '平均输入 SNR %s。要求 BER ≤ 1×10⁻³。'],m.bits,m.frames,m.e2eErrors,app.berText(m),m.upper,m.snrText);
                if m.bits<5000
                    app.setVerdict(false,'','位数不足 5000，仅作参考'); app.DemoVerdict.FontColor=app.Warn;
                else
                    app.setVerdict(pass,'满足 BER ≤ 10⁻³','未满足 BER ≤ 10⁻³');
                end
            end
            if ~capture.transportValid
                app.setVerdict(false,'',sprintf('采集无效（欠载 %d，溢出 %d）',capture.underruns,capture.overruns));
            end
            app.SummaryLabel.Text=sprintf('%s ｜ TX 增益 %g dB，幅度 %g，RX 增益 50 dB，433 MHz，RF A → RF B ｜ 同步：帧起点中位数 %.3f s，频偏中位数 %.2f Hz ｜ 数据：%s', ...
                app.modeName(capture.mode),capture.txGainDb,m.amp,median(t.PhysicalStartSeconds,'omitnan'),median(t.PhysicalCfoHz,'omitnan'),folder);
            % ---------------- tables ----------------
            if height(p)>0
                if ~ismember('OfficialSnr2500Db',p.Properties.VariableNames),p.OfficialSnr2500Db=nan(height(p),1);end
                app.FrameTable.Data=p(:,{'Frame','TxMessage','RxMessage','InputSnr2500Db','OfficialSnr2500Db','DecodeStatus','ComparedBits','BitErrors','FrameStartInWindowSeconds','PhysicalCfoHz'});
                app.FrameTable.ColumnName={'帧','发送消息','接收消息','输入 SNR dB','官方 SNR','状态','比较位','错误位','帧起点 s','频偏 Hz'};
            else
                app.FrameTable.Data=t;
            end
            names={'01_time_waveforms.png','02_spectra.png','03_waterfalls.png','05_sync.png','06_system_flow.png','07_phase_continuity.png'};
            for k=1:numel(names)
                path=fullfile(exported,names{k});
                if isfile(path),app.RubricImages{k}.ImageSource=path;else,app.RubricImages{k}.ImageSource='';end
            end
            if isfile(fullfile(exported,'encoded_and_demodulated_symbols.csv'))
                app.SymbolTable.Data=readtable(fullfile(exported,'encoded_and_demodulated_symbols.csv'));
                textParts={fileread(fullfile(exported,'test_parameters.json')),fileread(fullfile(exported,'runtime_quality.json')),fileread(fullfile(exported,'performance_summary.json'))};
                app.QualityArea.Value=splitlines(string(strjoin(textParts,newline)));
            else
                app.SymbolTable.Data={};app.QualityArea.Value={'这组尚未生成评分材料。'};
            end
            % ---------------- per-run plots ----------------
            snr=t.InputSnr2500Db; good=logical(t.Correct);
            cla(app.SnrAxes); hold(app.SnrAxes,'on');
            plot(app.SnrAxes,t.Frame,snr,'-','Color',[.75 .8 .85],'LineWidth',1);
            scatter(app.SnrAxes,t.Frame(good),snr(good),28,app.Teal,'filled');
            scatter(app.SnrAxes,t.Frame(~good),snr(~good),34,app.Bad,'x','LineWidth',1.5);
            hold(app.SnrAxes,'off'); grid(app.SnrAxes,'on');
            xlabel(app.SnrAxes,'帧号'); ylabel(app.SnrAxes,'输入 SNR / dB'); title(app.SnrAxes,'逐帧输入 SNR（● 正确  × 未解出/错）');
            v=snr(isfinite(snr)); if ~isempty(v), ylim(app.SnrAxes,[floor(min(v))-2 ceil(max(v))+2]); end
            xlim(app.SnrAxes,[0.5 max(t.Frame)+0.5]);
            err=zeros(height(t),1);
            if height(p)>0, e=p.BitErrors; e(~isfinite(e))=72; err=e(:); err(~good & ~logical(t.Wrong))=72; end
            b=bar(app.DecodeAxes,t.Frame,err,'FaceColor',app.Bad); b.EdgeColor='none';
            ylim(app.DecodeAxes,[0 75]); grid(app.DecodeAxes,'on'); xlabel(app.DecodeAxes,'帧号'); ylabel(app.DecodeAxes,'错误位 / 72');
            title(app.DecodeAxes,sprintf('逐帧错误位：合计 %d / %d 位',m.e2eErrors,m.bits));
            if m.e2eErrors==0, text(app.DecodeAxes,mean(xlim(app.DecodeAxes)),37,'全部帧 0 错误位','HorizontalAlignment','center','FontSize',16,'FontWeight','bold','Color',app.Good); end
            xlim(app.DecodeAxes,[0.5 max(t.Frame)+0.5]);
            plot(app.TimingAxes,t.Frame,t.PhysicalStartSeconds,'-o','Color',app.Teal,'LineWidth',1.5,'MarkerFaceColor',app.Teal);
            xlabel(app.TimingAxes,'帧号'); ylabel(app.TimingAxes,'s'); title(app.TimingAxes,'时间同步：各分析窗口内检测到的帧起点');
            plot(app.CfoAxes,t.Frame,t.PhysicalCfoHz,'-o','Color',[.18 .38 .65],'LineWidth',1.5,'MarkerFaceColor',[.18 .38 .65]);
            xlabel(app.CfoAxes,'帧号'); ylabel(app.CfoAxes,'Hz'); title(app.CfoAxes,'频率同步：估计的物理频偏');
            a=struct('output','');
            if isfile(fullfile(folder,'official_average.json')), a=jsondecode(fileread(fullfile(folder,'official_average.json'))); end
            app.EvidenceArea.Value=splitlines(string(sprintf('数据目录：%s\n\n官方解码器输出（摘录）：\n%s',folder,a.output)));
        end
        function startJob(app,action)
            if app.Busy, return; end
            mode=app.ModeField.Value; message=app.MessageField.Value;
            if strcmp(action,'rf')
                try,accel_test_plan(mode,message);catch ME,uialert(app.UIFigure,ME.message,'检查消息');return;end
            end
            app.JobFolder=fullfile(app.OutputRoot,'ui_jobs',char(datetime('now','Format','yyyyMMdd_HHmmss_SSS')));
            mkdir(app.JobFolder);
            tag=['rf_ui_' char(datetime('now','Format','yyyyMMdd_HHmmss_SSS'))];
            job=struct('action',action,'folder',app.JobFolder,'outputRoot',app.OutputRoot,'tag',tag,'gain',app.GainField.Value, ...
                'amplitude',app.AmpField.Value,'sourceFolder',app.LastFolder,'mode',mode,'message',message);
            jobFile=fullfile(app.JobFolder,'job.mat'); save(jobFile,'job');
            code=sprintf('addpath(''%s''); accel_ui_worker(''%s'');',strrep(fileparts(mfilename('fullpath')),'''',''''''),strrep(jobFile,'''',''''''));
            args=java.util.ArrayList;
            args.add(java.lang.String(fullfile(matlabroot,'bin','matlab')));
            args.add(java.lang.String('-batch')); args.add(java.lang.String(code));
            builder=java.lang.ProcessBuilder(args);
            workerEnv=builder.environment();
            workerEnv.put('JT65_JT9',getenv('JT65_JT9'));
            workerEnv.put('USRP_SERIAL',getenv('USRP_SERIAL'));
            builder.redirectErrorStream(true);
            builder.redirectOutput(java.io.File(fullfile(app.JobFolder,'worker.log')));
            try
                app.Process=builder.start(); app.Busy=true; app.setControls('off');
                if strcmp(action,'rf')
                    app.DemoVerdict.Text='进行中…'; app.DemoVerdict.FontColor=app.Muted;
                    if strcmp(mode,'single'), app.DemoTx.Text=upper(strtrim(message)); app.DemoRx.Text='…'; end
                end
                app.StatusLabel.Text='正在启动独立 MATLAB 工作进程；日志保存在本次 ui_jobs 目录。';
                app.PollTimer=timer('ExecutionMode','fixedSpacing','Period',1,'TimerFcn',@(~,~)app.pollJob());
                start(app.PollTimer);
            catch ME
                app.Busy=false; app.setControls('on'); app.updateMode();
                app.StatusLabel.Text=['启动失败：' ME.message];
                rethrow(ME);
            end
        end
        function pollJob(app)
            if ~app.Busy, return; end
            f=fullfile(app.JobFolder,'status.txt');
            if isfile(f), app.StatusLabel.Text=fileread(f); end
            if app.Process.isAlive(), return; end
            stop(app.PollTimer); delete(app.PollTimer); app.PollTimer=[];
            app.Busy=false; app.setControls('on'); app.updateMode();
            f=fullfile(app.JobFolder,'done.mat');
            if isfile(f)
                d=load(f,'result');
                if strcmp(d.result.action,'rf')
                    app.refreshResults(d.result.folder);
                    app.StatusLabel.Text=['本次收发及官方解码已完成，射频已停止。数据：' d.result.folder];
                    if isfield(d.result,'transportValid') && ~d.result.transportValid
                        app.StatusLabel.Text='本组采集无效；已保存诊断表与图，不计入性能成绩。';
                    end
                elseif strcmp(d.result.action,'export')
                    app.refreshResults(d.result.folder);
                    app.StatusLabel.Text=['评分图表已生成，无射频发射：' d.result.folder];
                    app.exportBundle();
                else
                    app.StatusLabel.Text=['软件检查通过；未启动射频。结果：' d.result.folder];
                end
            else
                f=fullfile(app.JobFolder,'error.txt');
                msg=['工作进程未完成，查看 ' fullfile(app.JobFolder,'worker.log')];
                if isfile(f), msg=fileread(f); end
                app.StatusLabel.Text='本次未完成，不能记为成功；原始记录保留。';
                uialert(app.UIFigure,msg,'本次测试未完成');
            end
        end
        function updateMode(app)
            if app.Busy, return; end
            if strcmp(app.ModeField.Value,'single')
                app.MessageField.Enable='on';
                app.GainField.Value=app.DemoGain; app.AmpField.Value=app.DemoAmp;
                app.RunButton.Text='▶  发送 1 帧并接收';
                app.PlanLabel.Text=sprintf('直观演示：发送上面的消息 1 帧\n射频 2.52 s，总计约 15 s（含官方译码）');
            else
                app.MessageField.Enable='off';
                app.GainField.Value=app.AcceptGain; app.AmpField.Value=app.AcceptAmp;
                app.RunButton.Text='▶  开始 5040 位验收';
                app.PlanLabel.Text=sprintf(['70 条随机消息 × 72 位 = 5040 位\n射频 178 s + 译码约 1～2 分钟，共约 5 分钟\n' ...
                    '默认幅度对应约 −20 dB；SNR 偏离时：幅度 ×1.12 ≈ +1 dB']);
            end
        end
        function exportScreenshot(app,path)
            if nargin<2
                [name,folder]=uiputfile('*.png','保存当前展示页',fullfile(app.LastFolder,'展示截图.png'));
                if isequal(name,0), return; end
                path=fullfile(folder,name);
            end
            drawnow; exportapp(app.UIFigure,path);
        end
        function exportBundle(app)
            if app.Busy,return;end
            source=fullfile(app.LastFolder,'rubric_export');
            if ~isfile(fullfile(source,'07_phase_continuity.png'))
                app.startJob('export'); return;
            end
            [name,folder]=uiputfile('*.zip','导出本组评分材料',fullfile(app.LastFolder,'评分材料.zip'));
            if isequal(name,0),return;end
            zip(fullfile(folder,name),{'rubric_export'},app.LastFolder);
            app.StatusLabel.Text=['已导出波形、频谱、瀑布图、SNR/BER 表与参数：' fullfile(folder,name)];
        end
        function openReport(app)
            report=fullfile(app.LastFolder,'rubric_export','index.html');
            if ~isfile(report),report=fullfile(app.OutputRoot,'加速JT65真机报告.html');end
            web(report,'-browser');
        end
        function delete(app)
            if app.Busy
                error('请等待当前一组完成。关闭界面不能代替停止射频。');
            end
            if ~isempty(app.PollTimer) && isvalid(app.PollTimer), stop(app.PollTimer); delete(app.PollTimer); end
            if ~isempty(app.UIFigure) && isvalid(app.UIFigure), delete(app.UIFigure); end
        end
    end
    methods (Access=private)
        function m=metrics(~,folder,c,r)
            % End-to-end BER over all sent bits: undecoded frames count as 72 wrong bits.
            t=readtable(fullfile(folder,'official_results.csv'));
            frames=height(t); correct=sum(t.Correct); wrong=sum(t.Wrong); missing=frames-correct-wrong;
            decodedErrors=0;
            if ismember('BitErrors',t.Properties.VariableNames)
                e=t.BitErrors; e=e(logical(t.Correct)|logical(t.Wrong)); decodedErrors=sum(e(isfinite(e)));
            end
            bits=72*frames; e2e=decodedErrors+72*missing;
            upper=betaincinv(0.95,e2e+1,max(bits-e2e,1)); % one-sided 95 % Clopper-Pearson bound
            snr=t.InputSnr2500Db;
            if ismember('PhysicalCfoHz',t.Properties.VariableNames)
                off=0; if isfield(c,'txFrequencyOffsetHz'), off=c.txFrequencyOffsetHz; end
                ok=abs(t.PhysicalCfoHz-off)<5; if any(ok), snr=snr(ok); end
            end
            snr=snr(isfinite(snr));
            snrText='—'; if ~isempty(snr), snrText=sprintf('%.1f dB',mean(snr)); end
            amp=0.1; if isfield(c,'txAmplitude'), amp=c.txAmplitude; end
            m=struct('frames',frames,'correct',correct,'wrong',wrong,'missing',missing,'bits',bits, ...
                'e2eErrors',e2e,'ber',e2e/bits,'upper',upper,'snrText',snrText,'amp',amp);
            m.decodedErrors=decodedErrors; m.r=r;
        end
        function s=berText(~,m)
            if m.e2eErrors==0, s='0'; else, s=sprintf('%.2e',m.ber); end
        end
        function setVerdict(app,ok,okText,badText)
            if ok
                app.DemoVerdict.Text=['✓  ' okText]; app.DemoVerdict.FontColor=app.Good;
                app.DemoRx.FontColor=app.Good;
            else
                app.DemoVerdict.Text=['✗  ' badText]; app.DemoVerdict.FontColor=app.Bad;
                app.DemoRx.FontColor=app.Bad;
            end
        end
        function setControls(app,state)
            app.RunButton.Enable=state; app.VerifyButton.Enable=state; app.GainField.Enable=state;
            app.AmpField.Enable=state; app.ModeField.Enable=state; app.MessageField.Enable=state;
        end
        function s=modeName(~,mode)
            switch mode
                case 'single', s='单帧演示';
                case 'distinct70', s='5040 位验收';
                otherwise, s='15 条测试';
            end
        end
        function s=shortTime(~,name)
            tok=regexp(name,'(\d{8})_(\d{6})','tokens','once');
            s=name; if ~isempty(tok), s=sprintf('%s-%s %s:%s',tok{1}(5:6),tok{1}(7:8),tok{2}(1:2),tok{2}(3:4)); end
        end
        function closeRequest(app)
            if app.Busy
                uialert(app.UIFigure,'正在处理当前一组。70 帧采集约 178 秒，之后还需逐帧官方解码；请等状态显示完成再关闭。','当前测试仍在运行');
            else, delete(app); end
        end
        function card(app,parent,k,title,accent)
            panel=uipanel(parent,'BorderType','none','BackgroundColor',[1 1 1]);
            g=uigridlayout(panel,[3 2],'RowHeight',{18,36,16},'ColumnWidth',{5,'1x'},'Padding',[0 10 10 10], ...
                'RowSpacing',2,'ColumnSpacing',10,'BackgroundColor',[1 1 1]);
            bar=uipanel(g,'BorderType','none','BackgroundColor',accent); bar.Layout.Row=[1 3]; bar.Layout.Column=1;
            app.CardTitles{k}=uilabel(g,'Text',title,'FontSize',12,'FontColor',app.Muted); app.CardTitles{k}.Layout.Row=1; app.CardTitles{k}.Layout.Column=2;
            app.CardValues{k}=uilabel(g,'Text','—','FontSize',24,'FontWeight','bold','FontColor',app.Navy); app.CardValues{k}.Layout.Row=2; app.CardValues{k}.Layout.Column=2;
            app.CardNotes{k}=uilabel(g,'Text','','FontSize',10.5,'FontColor',app.Muted); app.CardNotes{k}.Layout.Row=3; app.CardNotes{k}.Layout.Column=2;
        end
        function createComponents(app,visible)
            navy=app.Navy; teal=app.Teal; bg=app.Bg; white=[1 1 1]; muted=app.Muted;
            app.UIFigure=uifigure('Name','JT65B 加速短帧收发 · USRP B210','Position',[30 35 1460 860], ...
                'Color',bg,'Visible',visible,'CloseRequestFcn',@(~,~)app.closeRequest());
            root=uigridlayout(app.UIFigure,[3 2],'RowHeight',{70,'1x',26},'ColumnWidth',{300,'1x'}, ...
                'Padding',[16 12 16 8],'RowSpacing',12,'ColumnSpacing',14,'BackgroundColor',bg);
            % ---------------- header ----------------
            header=uipanel(root,'BackgroundColor',navy,'BorderType','none'); header.Layout.Row=1; header.Layout.Column=[1 2];
            hg=uigridlayout(header,[2 2],'ColumnWidth',{'1x',520},'RowHeight',{34,20},'Padding',[22 6 22 6],'RowSpacing',0,'BackgroundColor',navy);
            uilabel(hg,'Text','JT65B 弱信号收发实验台','FontSize',24,'FontWeight','bold','FontColor',white);
            uilabel(hg,'Text','RF A  TX/RX  ──  433 MHz  ─▶  RF B  RX2','FontSize',16,'FontWeight','bold','FontColor',[.55 .88 .9],'HorizontalAlignment','right');
            uilabel(hg,'Text','RS(63,12) · 64-FSK · 伪随机同步 · WSJT-X 官方 JT65B 译码','FontSize',12,'FontColor',[.75 .81 .88]);
            uilabel(hg,'Text','USRP B210 · 204.8 kS/s · 一帧射频 2.52 s（虚拟 46.811 s）','FontSize',12,'FontColor',[.75 .81 .88],'HorizontalAlignment','right');
            % ---------------- side panel ----------------
            side=uipanel(root,'BorderType','none','BackgroundColor',white); side.Layout.Row=2; side.Layout.Column=1;
            heights={26,30,20,34,10,22,48,48,62,46,30,10,22,30,30,30,'1x'};
            sg=uigridlayout(side,[numel(heights) 1],'RowHeight',heights,'RowSpacing',6,'Padding',[16 14 16 12], ...
                'BackgroundColor',white,'Scrollable','on');
            uilabel(sg,'Text','实验控制','FontSize',17,'FontWeight','bold','FontColor',navy);
            app.ModeField=uidropdown(sg,'Items',{'① 直观演示 · 单帧消息','② 5040 位误码验收 · 70 条随机消息'}, ...
                'ItemsData',{'single','distinct70'},'Value','single','FontSize',13,'ValueChangedFcn',@(~,~)app.updateMode());
            uilabel(sg,'Text','发送消息（最多 13 个字符）','FontSize',11,'FontColor',muted);
            app.MessageField=uieditfield(sg,'text','Value','HELLO','FontSize',18,'FontWeight','bold','FontColor',navy, ...
                'HorizontalAlignment','center','Tooltip','单帧演示的消息；发送时自动转大写。验收模式自动生成 70 条随机不同消息。');
            uilabel(sg,'Text','');
            uilabel(sg,'Text','发射参数','FontSize',13,'FontWeight','bold','FontColor',teal);
            gg=uigridlayout(sg,[2 2],'RowHeight',{16,26},'Padding',[0 0 0 0],'RowSpacing',2,'ColumnSpacing',8,'BackgroundColor',white);
            uilabel(gg,'Text','TX 增益 / dB','FontSize',11,'FontColor',muted); uilabel(gg,'Text','TX 数字幅度','FontSize',11,'FontColor',muted);
            app.GainField=uieditfield(gg,'numeric','Value',24,'Limits',[0 40],'FontSize',13);
            app.AmpField=uieditfield(gg,'numeric','Value',0.1,'Limits',[1e-4 1],'ValueDisplayFormat','%.4g','FontSize',13);
            rg=uigridlayout(sg,[2 2],'RowHeight',{16,26},'Padding',[0 0 0 0],'RowSpacing',2,'ColumnSpacing',8,'BackgroundColor',white);
            uilabel(rg,'Text','RX 增益 / 中心频率','FontSize',11,'FontColor',muted); uilabel(rg,'Text','设备','FontSize',11,'FontColor',muted);
            uieditfield(rg,'text','Value','50 dB / 433 MHz','Editable','off','FontSize',12); uieditfield(rg,'text','Value','B210','Editable','off','FontSize',12);
            app.PlanLabel=uilabel(sg,'Text','','FontSize',11,'FontColor',muted,'WordWrap','on');
            app.RunButton=uibutton(sg,'Text','▶  发送 1 帧并接收','FontSize',16,'FontWeight','bold','BackgroundColor',teal,'FontColor',white, ...
                'ButtonPushedFcn',@(~,~)app.startJob('rf'));
            app.VerifyButton=uibutton(sg,'Text','软件自检（不发射）','ButtonPushedFcn',@(~,~)app.startJob('preflight'));
            uilabel(sg,'Text','');
            uilabel(sg,'Text','历史记录（RF A → RF B）','FontSize',13,'FontWeight','bold','FontColor',teal);
            app.BatchField=uidropdown(sg,'FontSize',11,'ValueChangedFcn',@(~,~)app.showBatch());
            uibutton(sg,'Text','刷新记录','ButtonPushedFcn',@(~,~)app.refreshResults());
            links=uigridlayout(sg,[1 2],'Padding',[0 0 0 0],'ColumnSpacing',6,'BackgroundColor',white);
            uibutton(links,'Text','保存截图','ButtonPushedFcn',@(~,~)app.exportScreenshot());
            uibutton(links,'Text','导出图表 + CSV','ButtonPushedFcn',@(~,~)app.exportBundle());
            uilabel(sg,'Text',sprintf('打开界面只读结果，不自动发射。\n每次点击只采一组，结束后自动释放 USRP。'),'FontColor',muted,'FontSize',10.5,'VerticalAlignment','bottom');
            % ---------------- main area ----------------
            main=uigridlayout(root,[4 1],'RowHeight',{128,104,'1x',40},'Padding',[0 0 0 0],'RowSpacing',12,'BackgroundColor',bg);
            main.Layout.Row=2; main.Layout.Column=2;
            demo=uipanel(main,'BorderType','none','BackgroundColor',white);
            dg=uigridlayout(demo,[2 4],'RowHeight',{'1x',26},'ColumnWidth',{'1x',60,'1x',330},'Padding',[22 8 22 8], ...
                'RowSpacing',2,'ColumnSpacing',10,'BackgroundColor',white);
            txg=uigridlayout(dg,[2 1],'RowHeight',{18,'1x'},'Padding',[0 0 0 0],'RowSpacing',0,'BackgroundColor',white);
            uilabel(txg,'Text','发送 · RF A','FontSize',12,'FontColor',muted);
            app.DemoTx=uilabel(txg,'Text','—','FontSize',34,'FontWeight','bold','FontColor',navy,'FontName','Menlo');
            app.DemoArrow=uilabel(dg,'Text','→','FontSize',40,'FontColor',teal,'HorizontalAlignment','center');
            rxg=uigridlayout(dg,[2 1],'RowHeight',{18,'1x'},'Padding',[0 0 0 0],'RowSpacing',0,'BackgroundColor',white);
            uilabel(rxg,'Text','接收 · RF B','FontSize',12,'FontColor',muted);
            app.DemoRx=uilabel(rxg,'Text','—','FontSize',34,'FontWeight','bold','FontColor',app.Good,'FontName','Menlo');
            app.DemoVerdict=uilabel(dg,'Text','','FontSize',22,'FontWeight','bold','FontColor',app.Good,'HorizontalAlignment','right','WordWrap','on');
            app.DemoCaption=uilabel(dg,'Text','','FontSize',11.5,'FontColor',muted,'WordWrap','on');
            app.DemoCaption.Layout.Row=2; app.DemoCaption.Layout.Column=[1 4];
            cards=uigridlayout(main,[1 4],'Padding',[0 0 0 0],'ColumnSpacing',12,'BackgroundColor',bg);
            app.CardTitles=cell(1,4); app.CardValues=cell(1,4); app.CardNotes=cell(1,4);
            app.card(cards,1,'输入 SNR',teal);
            app.card(cards,2,'正确帧',[.18 .38 .65]);
            app.card(cards,3,'错误位 / 发送位',app.Warn);
            app.card(cards,4,'误比特率 BER',app.Good);
            tabs=uitabgroup(main);
            detail=uitab(tabs,'Title','逐帧结果','BackgroundColor',white); app.ResultsTab=detail;
            dtg=uigridlayout(detail,[2 1],'RowHeight',{'1x','1x'},'Padding',[12 12 12 8],'RowSpacing',10,'BackgroundColor',white);
            charts=uigridlayout(dtg,[1 2],'Padding',[0 0 0 0],'ColumnSpacing',18,'BackgroundColor',white);
            app.SnrAxes=uiaxes(charts); app.DecodeAxes=uiaxes(charts);
            app.FrameTable=uitable(dtg,'BackgroundColor',[white;.965 .975 .985],'FontSize',11);
            app.FrameTable.ColumnWidth={40,135,135,80,70,70,60,60,70,70};
            sync=uitab(tabs,'Title','时间与频率同步','BackgroundColor',white);
            syncGrid=uigridlayout(sync,[2 1],'Padding',[12 14 12 8],'RowSpacing',18,'BackgroundColor',white);
            app.TimingAxes=uiaxes(syncGrid); app.CfoAxes=uiaxes(syncGrid);
            for ax=[app.SnrAxes,app.DecodeAxes,app.TimingAxes,app.CfoAxes]
                ax.FontSize=10; ax.Box='on'; ax.XGrid='on'; ax.YGrid='on'; ax.Toolbar.Visible='off'; ax.GridAlpha=0.12;
            end
            figures=uitab(tabs,'Title','波形 · 频谱 · 瀑布图','BackgroundColor',white);
            imageGrid=uigridlayout(figures,[1 1],'BackgroundColor',white,'Padding',[5 5 5 5]);
            imageTabs=uitabgroup(imageGrid);app.RubricImages=cell(1,6);
            imageTitles={'时域波形','频谱','瀑布图','同步检测','处理流程','相位连续'};
            for k=1:6
                it=uitab(imageTabs,'Title',imageTitles{k},'BackgroundColor',white);
                ig=uigridlayout(it,[1 1],'BackgroundColor',white,'Padding',[2 2 2 2]);
                app.RubricImages{k}=uiimage(ig,'ScaleMethod','fit');
            end
            coding=uitab(tabs,'Title','编码符号与参数','BackgroundColor',white);
            cg=uigridlayout(coding,[1 2],'ColumnWidth',{'1x','1x'},'Padding',[12 12 12 12],'BackgroundColor',white);
            app.SymbolTable=uitable(cg,'FontSize',11);
            app.QualityArea=uitextarea(cg,'Editable','off','FontSize',11,'FontName','Menlo');
            ov=uitab(tabs,'Title','全部记录','BackgroundColor',white);
            og=uigridlayout(ov,[2 1],'RowHeight',{'1x',110},'Padding',[12 12 12 8],'BackgroundColor',white);
            app.OverviewTable=uitable(og,'ColumnName',{'模式','TX dB','幅度','输入 SNR','正确帧','错误位','采集','数据组'}, ...
                'ColumnWidth',{90,55,60,80,70,90,50,'auto'},'BackgroundColor',[white;.965 .975 .985],'ForegroundColor',navy,'FontSize',11);
            app.EvidenceArea=uitextarea(og,'Editable','off','FontName','Menlo','FontSize',10.5);
            help=uitab(tabs,'Title','使用说明','BackgroundColor',white);
            hg2=uigridlayout(help,[1 1],'BackgroundColor',white,'Padding',[14 14 14 14]);
            uitextarea(hg2,'Editable','off','FontSize',14,'FontColor',navy,'Value',{
                '接线：发射天线接 RF A 的 TX/RX 口（ch1），接收天线接 RF B 的 RX2 口（ch2）；B210 用 USB 连接电脑。'
                ''
                '① 直观演示：输入 HELLO 等消息，点「发送 1 帧并接收」。默认 TX 增益 24 dB、幅度 0.1（强信号）。'
                '   约 15 秒后上方显示「发送 HELLO → 接收 HELLO ✓」。'
                ''
                '② 5040 位误码验收：自动生成 70 条不同随机消息（70 × 72 = 5040 位），默认 TX 增益 0 dB、幅度 0.004，'
                '   对应输入 SNR 约 −20 dB（2500 Hz 参考带宽）。射频 178 秒，加官方译码共约 5 分钟。'
                '   判据：BER ≤ 1×10⁻³。0 个错误时 5040 位的 95% 置信上限约为 6×10⁻⁴，满足要求；'
                '   一帧未解出就是 72 个错误位（1.4%），所以要求 70 帧全部正确。'
                '   实验室信道会慢慢变化：若卡片上的 SNR 明显高于 −18 dB 或低于 −21 dB，可调幅度（×1.12 ≈ +1 dB，×0.89 ≈ −1 dB）。'
                ''
                'SNR：在有效帧内用频谱估计，2500 Hz 参考带宽；BER：解出的 72 位与发送的 72 位逐位比较，未解出帧全部计为错误。'
                '数据保存在 outputs/jt65_accelerated_20261027/rf_ui_时间戳/；打开界面不会发射，每次点击只采一组。'});
            footer=uipanel(main,'BorderType','none','BackgroundColor',[.9 .945 .95]);
            fg=uigridlayout(footer,[1 1],'Padding',[14 4 14 4],'BackgroundColor',[.9 .945 .95]);
            app.SummaryLabel=uilabel(fg,'FontSize',11,'FontColor',navy,'WordWrap','on');
            app.StatusLabel=uilabel(root,'Text','已载入实测记录；当前没有启动射频。','FontSize',11,'FontColor',muted,'WordWrap','on');
            app.StatusLabel.Layout.Row=3; app.StatusLabel.Layout.Column=[1 2];
        end
    end
end
