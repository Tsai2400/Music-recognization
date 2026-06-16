% compare_parameters.m
% 音樂辨識系統：不同 FFT 點數之星座圖與指紋量對比實驗
%
% 本腳本引導使用者選擇一首歌曲，並：
%   1. 分別以 1024, 2048, 4096 點 FFT 建立該歌曲指紋庫，統計全歌指紋量
%   2. 擷取歌曲中段 5 秒音訊，在 1x3 佈局中繪製三者的星座圖 (時間-頻率散點圖)，並於標題註明星點數
%   3. 在獨立的第二個視窗中，單獨繪製全歌指紋量對比長條圖。

clear; clc; close all;

fprintf('==================================================\n');
fprintf('     音樂辨識系統：不同 FFT 點數之星座圖與指紋量實驗   \n');
fprintf('==================================================\n');

% ------------------ 1. 選擇實驗音訊 ------------------
[file_name, file_path] = uigetfile({'*.mp3;*.wav;*.m4a', '音訊檔案 (*.mp3, *.wav, *.m4a)'}, ...
                                  '請選擇一首歌曲進行對比實驗');
if isequal(file_name, 0)
    fprintf('使用者取消操作。實驗終止。\n');
    return;
end
full_path = fullfile(file_path, file_name);

% 載入原始音訊
fprintf('正在讀入並準備音訊...\n');
[x_orig, fs_orig] = audioread(full_path);
if size(x_orig, 2) > 1
    x_orig = mean(x_orig, 2);
end

% 擷取歌曲中段 30 秒作為測試訊號 (與辨識的最長時長一致)
test_start_t = 20; % 從第 20 秒開始
test_dur = 30;     % 擷取 30 秒
fs_target = 11025;
w_size = 6;

start_sample = round(test_start_t * fs_orig) + 1;
end_sample = start_sample + round(test_dur * fs_orig) - 1;

if end_sample > length(x_orig)
    start_sample = 1;
    end_sample = min(length(x_orig), round(test_dur * fs_orig));
end
x_test_clip = x_orig(start_sample:end_sample);

% 重採樣測試音訊
x_test = resample(x_test_clip, fs_target, fs_orig);

% ------------------ 2. 執行不同 FFT 點數測試 ------------------
fft_sizes = [1024, 2048, 4096];
num_fft = length(fft_sizes);

hash_counts = zeros(num_fft, 1);
peak_counts = zeros(num_fft, 1);

% 用於保存散點圖數據
scatter_data = cell(num_fft, 1);

for i = 1:num_fft
    N = fft_sizes(i);
    overlap = N / 2;
    
    % 2.1 建立臨時庫以獲取全歌指紋量
    fprintf('\n>>> 正在分析全歌並建立臨時指紋庫 (FFT = %d 點)...\n', N);
    db_temp.songs = {};
    db_temp.hashMap = containers.Map('KeyType', 'double', 'ValueType', 'any');
    db_temp = add_song(db_temp, full_path, 'TestSong', fs_target, N, w_size);
    hash_counts(i) = db_temp.hashMap.Count;
    
    % 2.2 計算 5 秒測試片段的時頻譜並提取星點
    [S, F, T] = spectrogram(x_test, hann(N), overlap, N, fs_target);
    magS = abs(S);
    threshold = quantile(magS(:), 0.95);
    peaks = extract_peaks(magS, w_size, threshold);
    
    peak_counts(i) = size(peaks, 1);
    
    % 轉換為物理時間 (秒) 與頻率 (Hz)
    peak_freq_hz = F(peaks(:, 1));
    peak_time_sec = T(peaks(:, 2));
    
    % 儲存散點數據
    scatter_data{i}.time = peak_time_sec;
    scatter_data{i}.freq = peak_freq_hz;
end

% ------------------ 3. 繪製圖表 ------------------
colors = {[0.8 0.2 0.2], [0.2 0.7 0.2], [0.2 0.2 0.8]};

% 圖表 1：星座圖散點圖 (1x3 佈局)
figure('Name', '不同 FFT 點數之星座圖對比', 'NumberTitle', 'off', 'Position', [100, 150, 1200, 400]);
for i = 1:3
    N = fft_sizes(i);
    subplot(1, 3, i);
    scatter(scatter_data{i}.time, scatter_data{i}.freq, 30, 'filled', ...
            'MarkerFaceColor', colors{i}, 'MarkerFaceAlpha', 0.6);
    grid on;
    xlim([0, test_dur]);
    ylim([0, fs_target / 2]);
    title(sprintf('FFT = %d 點 (30秒星點數: %d)', N, peak_counts(i)));
    xlabel('時間 (秒)');
    ylabel('頻率 (Hz)');
end

% 圖表 2：獨立的全歌指紋量長條圖
figure('Name', '不同 FFT 點數之指紋量對比', 'NumberTitle', 'off', 'Position', [500, 150, 500, 420]);
bar(categorical(fft_sizes), hash_counts, 0.5, 'FaceColor', [0.2 0.6 0.8]);
grid on;
title('不同 FFT 點數下生成的全歌指紋總量');
xlabel('FFT Window Size (點)');
ylabel('指紋數量 (Hashes)');
% 設置 Y 軸上限留出 15% 的空間，防止柱狀圖頂端文字與圖表標題重疊
ylim([0, max(hash_counts) * 1.15]);
for i = 1:num_fft
    text(i, hash_counts(i) + 100, sprintf('%d', hash_counts(i)), ...
         'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', 'FontWeight', 'bold');
end

fprintf('\n==================================================\n');
fprintf('🎉 實驗完成！星座圖與指紋量圖表已成功繪製在兩個獨立視窗中。\n');
fprintf('您可以將這些圖表直接複製貼入您的期末報告中。\n');
fprintf('==================================================\n');
