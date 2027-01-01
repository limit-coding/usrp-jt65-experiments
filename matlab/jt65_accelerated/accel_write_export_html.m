function accel_write_export_html(folder)
T=readtable(fullfile(folder,'snr_ber_per_frame.csv'),'TextType','string');
p=jsondecode(fileread(fullfile(folder,'test_parameters.json')));
q=jsondecode(fileread(fullfile(folder,'runtime_quality.json')));
s=jsondecode(fileread(fullfile(folder,'performance_summary.json')));
fid=fopen(fullfile(folder,'index.html'),'w');clean=onCleanup(@()fclose(fid));
fprintf(fid,['<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' ...
    '<title>JT65 本组评分图表</title><style>body{font:16px/1.7 -apple-system,sans-serif;color:#142337;background:#f0f4f9;margin:0}' ...
    'main{max-width:1200px;margin:auto;padding:28px}header{background:#102036;color:white;padding:24px;border-radius:12px}' ...
    'section{background:white;border-radius:12px;padding:22px;margin:20px 0}img{width:100%%}table{border-collapse:collapse;width:100%%}' ...
    'td,th{padding:8px;border-bottom:1px solid #dce5ec;text-align:left;white-space:nowrap}.scroll{overflow:auto}a{color:#007780}pre{white-space:pre-wrap}</style><main>' ...
    '<header><h1>JT65B 本组测试与评分材料</h1><p>真实射频 2.52 秒/帧 · 同样样本恢复为 46.811 秒虚拟帧 · 官方 WSJT-X 解码</p></header>']);
fprintf(fid,'<section><p><b>数据来源：%s</b></p></section>',esc(p.dataSource));
if ~q.transportValid,fprintf(fid,'<section style="color:#a11"><h2>采集无效：本页仅供诊断，不计入性能成绩</h2><p>保留实际欠载、溢出等标志；不会将本组视为有效 BER 验证。</p></section>');end
fprintf(fid,'<section><h2>参数与运行质量</h2><p>消息 %s；设备 %s；中心频率 %.3f MHz；实际 TX/RX 采样率 %.6f / %.6f Sa/s；增益 TX %.1f / RX %.1f dB。</p>',esc(p.message),esc(p.serial),p.centerFrequencyHz/1e6,p.actualTxSampleRate,p.actualRxSampleRate,p.txGainDb,p.rxGainDb);
fprintf(fid,'<p>126 个符号，每符号 4096 点；FSK 间隔：物理 %.2f Hz / 虚拟 %.5f Hz。RX 溢出 %d、TX 欠载 %d、短读 %d、数字削顶样本 %d。采集有效：%d。</p>',p.physicalToneSpacingHz,p.virtualToneSpacingHz,q.overruns,q.underruns,q.shortReads,q.digitalClipSampleCount,q.transportValid);
fprintf(fid,'<p>模式 %s；发送 %d 帧；不同消息 %d 条；消息字段总计 %d 位。</p>',esc(p.mode),s.frames,s.distinctMessages,s.transmittedMessageFieldBits);
fprintf(fid,'<p><a href="test_parameters.json">完整参数</a> · <a href="runtime_quality.json">运行质量</a> · <a href="source_bits.csv">原始消息位</a> · <a href="encoded_and_demodulated_symbols.csv">编码与解调符号</a></p></section>');
fprintf(fid,'<section><h2>SNR 与误码结果对应表</h2><p>正确 %d/%d，成功率 %.2f%%；未解出 %d，错消息或多候选 %d。实际比较 %d 位，观察到错误 %d 位。</p>',s.correct,s.frames,100*s.successRate,s.missing,s.wrongOrAmbiguous,s.comparedBits,s.observedBitErrors);
fprintf(fid,'<p>本组实际比较 %d 位。是否达到 5000 个已比较位：%d。发送位数不代替实际比较位数。</p>',s.comparedBits,s.comparedBits>=5000 && q.transportValid);
fprintf(fid,'<p>未解出：比较位数 0，错误位数和 BER 未定义，仍计入帧失败率。已比较位的 BER 不能代替包含未解出情况的可靠性评价。每帧比较 72 个消息字段位；不同消息帧逐条独立解码，历史重复消息另作标注。本轮未证明长期 BER &lt; 0.001。</p><p>SNR 固定使用有效帧内频谱：以 Hann 窗校正后的音调功率估计信号，以同帧参考带内非音调频点估计噪声谱密度，按 2500 Hz 积分；不使用空闲时间噪声。官方整数报告仅在解码器给出消息时可用，独立估计与官方报告分别保存。</p>');
fprintf(fid,'<div class="scroll"><table><tr><th>帧</th><th>发送消息</th><th>接收消息</th><th>输入 SNR / dB · 2500 Hz</th><th>WSJT-X SNR / dB · 2500 Hz</th><th>状态</th><th>比较位数</th><th>错误位数</th><th>BER</th><th>同步状态</th></tr>');
for k=1:height(T)
    snr=NaN;
    if ismember('InputSnr2500Db',T.Properties.VariableNames),snr=T.InputSnr2500Db(k);
    elseif ismember('WavSnr2500Db',T.Properties.VariableNames),snr=T.WavSnr2500Db(k);
    elseif ismember('SnrVirtual2500Db',T.Properties.VariableNames),snr=T.SnrVirtual2500Db(k);end
    official=NaN;if ismember('OfficialSnr2500Db',T.Properties.VariableNames),official=T.OfficialSnr2500Db(k);end
    fprintf(fid,'<tr><td>%d</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%d</td><td>%s</td><td>%s</td><td>%s</td></tr>',T.Frame(k),esc(T.TxMessage(k)),esc(T.RxMessage(k)),num(snr),num(official),esc(T.DecodeStatus(k)),T.ComparedBits(k),num(T.BitErrors(k)),num(T.BER(k)),esc(T.SyncLockStatus(k)));
end
fprintf(fid,'</table></div><p><a href="snr_ber_per_frame.csv">逐帧 CSV</a> · <a href="performance_summary.json">统计汇总</a> · <a href="official_single_frame_output.txt">官方逐帧输出</a> · <a href="official_average.json">平均适用性／历史证据</a></p></section>');
names={'01_time_waveforms.png','02_spectra.png','03_waterfalls.png','04_snr_ber.png','05_sync.png','06_system_flow.png','07_phase_continuity.png'};
titles={'时域波形','发射与接收频谱','发射与接收瀑布图','SNR 与 BER','同步检测与频偏','系统框图','符号切换处相位连续'};
for k=1:numel(names),fprintf(fid,'<section><h2>%s</h2><img src="%s" alt="%s"></section>',titles{k},names{k},titles{k});end
fprintf(fid,'<section><h2>判读边界</h2><p>同步分数门限 6 为工程检测值，不代表经过统计标定的虚警概率；官方消息核对成功另作确认。真机绝对时间误差无发送时刻基准，因此留空；相对中位数的时间偏差单列。解调符号表是独立硬判决诊断，不冒充官方解码器内部软符号。</p><p>原始 IQ 和此前结果文件保留，图表为派生材料。TX 增益不能直接替代实测 SNR。</p></section></main></html>');
end
function x=esc(x)
x=string(x);if ismissing(x),x="";end
x=char(x);x=strrep(x,'&','&amp;');x=strrep(x,'<','&lt;');x=strrep(x,'>','&gt;');
end
function x=num(v)
if ~isfinite(v),x='未定义';else,x=sprintf('%.4g',v);end
end
