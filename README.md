# USRP B210 加速 JT65B 实验

`matlab/jt65_accelerated/` 是实验最终提交版的核心 MATLAB 源码，包含 JT65B 编码、短帧调制、B210 采集、接收同步、WSJT-X 解码接口和实验界面。`matlab/jt65_lab/` 和 `python/` 保留此前的实验实现。

## 环境与入口

- MATLAB R2025b、Communications Toolbox 和 Signal Processing Toolbox
- 解码与软件自检需要 WSJT-X 的 `jt9`。将 `jt9` 放到 `PATH`，或在 MATLAB 中把 `JT65_JT9` 设为该可执行文件的完整路径。
- 真机采集额外需要 Communications Toolbox Support Package for USRP Radio 和 USRP B210。将 `USRP_SERIAL` 设为所用设备的序列号。A 路 TX/RX 为发射端，B 路 RX2 为接收端。

从仓库根目录启动 MATLAB。

```matlab
addpath(fullfile(pwd, 'matlab', 'jt65_accelerated'));
% 如需指定外部解码器的位置：
% setenv('JT65_JT9', '/path/to/jt9');
run_accel_preflight();  % 纯软件自检，写入 outputs 下的 preflight_v3
launch_jt65_app;        % 打开界面；射频需要显式启动
```

软件自检与采集在本地生成 `outputs/`。此版本发布核心源码。
