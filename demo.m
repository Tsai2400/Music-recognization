% demo.m
% 音樂辨識系統 (Shazam 模擬器) - 期末專題主控展示腳本
%
% 執行此腳本即可啟動完整功能：
%   1. 建立/載入歌曲指紋資料庫 (.mat 檔案)
%   2. 啟用麥克風進行即時音樂識別與直方圖繪製
%   3. 引導執行參數對比分析

clear; clc; close all;

fprintf('==================================================\n');
fprintf('  DSP 期末專題：FFT 音樂指紋辨識系統 (Shazam 模擬) \n');
fprintf('==================================================\n');

% 設定全局預設參數
fs_target = 11025; % 降採樣採樣率 (平衡頻寬與運算效率)
fft_size = 2048;   % FFT 窗長 (時頻折衷)
w_size = 6;        % 星座圖篩選半徑 (網格為 13x13，提高特徵密度與抗噪性)
db_file = 'fingerprint_db.mat';

% ------------------ 1. 載入或建立資料庫 ------------------
choice_db = input('是否載入已存在的指紋資料庫？(y: 載入已存資料庫, n: 重新上傳歌曲建庫) [y]: ', 's');
if isempty(choice_db)
    choice_db = 'y';
end

database.songs = {};
database.hashMap = containers.Map('KeyType', 'double', 'ValueType', 'any');

if strcmpi(choice_db, 'y') && exist(db_file, 'file')
    fprintf('正在載入資料庫 "%s"...\n', db_file);
    load(db_file, 'database');
    fprintf('資料庫載入成功！目前資料庫中共有 %d 首歌曲：\n', length(database.songs));
    for s = 1:length(database.songs)
        fprintf('  [%d] %s\n', s, database.songs{s});
    end
    fprintf('\n');
    
    % 自動同步與檢查參數欄位
    if isfield(database, 'w_size') && isfield(database, 'fs_target') && isfield(database, 'fft_size')
        fs_target = database.fs_target;
        fft_size = database.fft_size;
        w_size = database.w_size;
        fprintf('  [自動同步] 已自動套用此資料庫建庫時的參數：\n');
        fprintf('             降採樣率: %d Hz, FFT Window Size: %d 點, 網格篩選半徑: %d\n\n', fs_target, fft_size, w_size);
    else
        fprintf('  ⚠️  [警告] 偵測到舊版或無參數記錄的資料庫！\n');
        fprintf('             當前即時辨識參數為：降採樣率: %d Hz, FFT Window Size: %d 點, 網格篩選半徑: %d\n', fs_target, fft_size, w_size);
        fprintf('             若辨識率低或失敗，建議退出後重新執行並選擇 [n] 重建資料庫以生成新特徵點。\n\n');
    end
else
    fprintf('開始建立全新的指紋資料庫...\n');
    choice_fft = input('請選擇建庫使用的 FFT 窗長 (1: 1024, 2: 2048 [預設], 3: 4096): ');
    if isempty(choice_fft)
        choice_fft = 2;
    end
    switch choice_fft
        case 1
            fft_size = 1024;
        case 2
            fft_size = 2048;
        case 3
            fft_size = 4096;
        otherwise
            fft_size = 2048;
    end
    fprintf('使用 FFT Size = %d 點進行建庫...\n\n', fft_size);
    
    % 引導使用者選取多個音樂檔案
    [files, path] = uigetfile({'*.mp3;*.wav;*.m4a', '音訊檔案 (*.mp3, *.wav, *.m4a)'}, ...
                              '選擇要加入資料庫的音樂檔案 (按住 Ctrl 可多選)', ...
                              'MultiSelect', 'on');
                          
    if isequal(files, 0)
        fprintf('未選擇任何檔案。建立空資料庫。\n');
    else
        if ischar(files)
            % 單選檔案，轉為 cell array 統一處理
            files = {files};
        end
        
        % 逐一加入歌曲
        for i = 1:length(files)
            file_name = files{i};
            full_path = fullfile(path, file_name);
            % 移除副檔名作為歌名
            [~, song_name, ~] = fileparts(file_name);
            database = add_song(database, full_path, song_name, fs_target, fft_size, w_size);
        end
        
        % 儲存資料庫到本地檔案，避免下次重複運算
        save(db_file, 'database');
        fprintf('資料庫已存檔為 "%s"。\n\n', db_file);
    end
end

if isempty(database.songs)
    error('資料庫為空！請至少加入一首歌曲才能進行辨識測試。');
end

% ------------------ 2. 選擇辨識或實驗 ------------------
while true
    fprintf('==================================================\n');
    fprintf('請選擇你要進行的演示項目：\n');
    fprintf('  [1] 麥克風即時收音辨識手機播歌\n');
    fprintf('  [2] 執行參數對比實驗 (繪製學術分析圖表)\n');
    fprintf('  [3] 退出程式\n');
    choice_op = input('請輸入選項 (1, 2 或 3): ', 's');
    
    if isempty(choice_op)
        choice_op = '1';
    end
    
    switch choice_op
        case '1'
            % 麥克風錄音辨識 (持續監聽，設定最長超時為 30 秒)
            rec_duration = 30; 
            [best_song, confidence, match_time] = identify_mic(database, rec_duration, fs_target, fft_size, w_size);
            
        case '2'
            % 執行對比腳本
            run('compare_parameters.m');
            
        case '3'
            fprintf('感謝使用！程式已結束。\n');
            break;
            
        otherwise
            fprintf('無效的選項，請重新輸入。\n');
    end
end
