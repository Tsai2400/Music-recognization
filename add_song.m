function database = add_song(database, file_path, song_name, fs_target, fft_size, w_size)
% add_song: 讀取音訊檔案、重採樣、分析頻譜特徵，並將指紋儲存至資料庫中
%
% 輸入參數:
%   database  - 全域指紋資料庫結構體 (包含 songs 和 hashMap)
%   file_path - 音訊檔案路徑
%   song_name - 歌曲名稱
%   fs_target - 目標採樣率 (Hz)
%   fft_size  - FFT 點數
%   w_size    - 星點網格篩選半徑
%
% 輸出參數:
%   database  - 更新後的全域資料庫結構體

    fprintf('--------------------------------------------------\n');
    fprintf('正在分析歌曲: "%s"\n', song_name);
    fprintf('檔案路徑: %s\n', file_path);
    
    % 1. 讀取音訊檔案
    try
        [x, fs] = audioread(file_path);
    catch err
        warning('讀取檔案失敗: %s. 跳過此歌曲。', err.message);
        return;
    end
    
    % 轉為單聲道 (Mono)
    if size(x, 2) > 1
        x = mean(x, 2);
    end
    
    % 重採樣到目標採樣率 (以平衡計算效能與辨識精準度)
    if fs ~= fs_target
        x = resample(x, fs_target, fs);
    end
    
    % 2. 計算時頻譜 (Spectrogram)
    overlap = fft_size / 2;
    [S, F, T] = spectrogram(x, hann(fft_size), overlap, fft_size, fs_target);
    magS = abs(S);
    
    % 3. 提取星座圖特徵星點
    % 動態閾值：去除全頻譜能量最低的 95% 部分，僅保留強震幅峰值點
    threshold = quantile(magS(:), 0.95);
    peaks = extract_peaks(magS, w_size, threshold);
    
    if isempty(peaks)
        warning('此歌曲未提取到特徵點，請調整參數！');
        return;
    end
    
    % 4. 配對生成雜湊指紋
    fan_out = 5;      % 每個錨點配對 5 個目標
    dt_min = 0.5;     % 最小時間差 0.5s
    dt_max = 3.0;     % 最大時間差 3.0s
    hashes = generate_hashes(peaks, T, fan_out, dt_min, dt_max);
    
    % 5. 寫入資料庫
    database.fs_target = fs_target;
    database.fft_size = fft_size;
    database.w_size = w_size;
    
    % 取得這首歌的新 ID
    if isempty(database.songs)
        song_id = 1;
        database.songs = {song_name};
    else
        song_id = length(database.songs) + 1;
        database.songs{song_id} = song_name;
    end
    
    % 將雜湊碼逐一存入 hashMap (以 Hash 碼作為 Key)
    num_hashes = size(hashes, 1);
    for i = 1:num_hashes
        key = hashes(i, 1);
        t_offset = hashes(i, 2);
        
        % 如果該雜湊碼已存在，則在匹配列表後面追加本首歌的 [SongID, OffsetTime]
        % 支援「一對多」匹配，這是 Shazam 處理同旋律或多重匹配的核心
        if isKey(database.hashMap, key)
            database.hashMap(key) = [database.hashMap(key); song_id, t_offset];
        else
            database.hashMap(key) = [song_id, t_offset];
        end
    end
    
    fprintf('指紋建立完成！\n');
    fprintf('星點數量: %d, 雜湊指紋數: %d\n', size(peaks, 1), num_hashes);
end
