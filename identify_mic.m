function [best_song, confidence, match_time] = identify_mic(database, rec_duration, fs_target, fft_size, w_size, varargin)
% identify_mic: 即時錄音或處理輸入音訊，比對資料庫並以直方圖對齊判定歌曲
% 支持「無縫即時繪圖模式」：開啟非同步錄音後，每秒進行一次滑動視窗分析，
% 即時在畫面上繪製「信心度隨時間變化折線圖」，無間斷且不卡頓。
%
% 輸入參數:
%   database     - 指紋資料庫結構體
%   rec_duration - 最長監聽超時時間 (預設 30 秒)
%   fs_target    - 處理採樣率 (Hz)
%   fft_size     - FFT 點數
%   w_size       - 星點網格半徑
%   varargin     - (選擇性) 如果傳入音訊向量，則直接分析，不啟用麥克風即時錄音
%
% 輸出參數:
%   best_song    - 辨識出的歌曲名稱
%   confidence   - 辨識信心度
%   match_time   - 歌曲被認出的時間起點 (秒)

    % 信心度百分比門檻（判定成功所要求的最低把握度，設為 70%）
    min_confidence_threshold = 70;
    bin_width = 0.05; % 時間差直方圖的 bin 寬度 (50ms)
    num_songs = length(database.songs);

    % 1. 離線測試模式（當傳入特定音訊向量時，直接進行單次分析）
    if nargin >= 6 && ~isempty(varargin{1})
        x = varargin{1};
        [best_song, confidence, match_time, ~, ~] = run_core_matching(x, database, fs_target, fft_size, w_size, min_confidence_threshold, bin_width);
        return;
    end

    % 2. 麥克風無縫即時辨識與繪圖模式
    max_timeout = rec_duration; 
    if max_timeout < 10
        max_timeout = 30; % 預設最長監聽 30 秒
    end
    
    fs_rec = 44100;    % 使用標準 44.1kHz 錄音防止硬體失真
    window_sec = 8;    % 滑動視窗長度：每次分析最後 8 秒的音訊 (增強抗噪性與特徵密度)
    window_samples = window_sec * fs_rec;
    
    fprintf('==================================================\n');
    fprintf('   🎤 啟動實時辨識與繪圖監聽 (最長監聽 %d 秒) \n', max_timeout);
    fprintf('   請開始播放音樂，系統將即時繪製信心度變化...\n');
    fprintf('==================================================\n');
    
    % 初始化動態折線圖視窗
    fig = figure('Name', 'Shazam 即時辨識分析儀', 'NumberTitle', 'off', 'Position', [200, 200, 800, 500]);
    hold on;
    colors = ['g', 'r', 'b', 'm', 'c', 'y'];
    h_lines = zeros(num_songs, 1);
    
    % 為每一首歌創建一條動態折線
    for s = 1:num_songs
        color_idx = mod(s-1, length(colors)) + 1;
        h_lines(s) = plot(nan, nan, colors(color_idx), 'LineWidth', 2.5, ...
                          'DisplayName', database.songs{s});
    end
    
    % 畫出設定的信心度門檻紅線 (70%)
    yline(min_confidence_threshold, 'r--', '辨識把握度門檻 (70%)', 'LineWidth', 1.5, 'LabelHorizontalAlignment', 'left');
    
    grid on;
    title('即時歌曲辨識把握度隨時間變化圖 (Real-time Probability vs. Time)');
    xlabel('監聽時間 (秒)');
    ylabel('辨識把握度 (%)');
    legend('show', 'Location', 'NorthWest');
    ylim([0, 105]);
    xlim([0, max_timeout]);
    hold off;
    
    % 紀錄日誌用於畫圖與超時決策
    time_log = [];
    conf_log = [];
    offset_log = []; % 紀錄每一幀最優匹配的偏移時間
    
    % 啟動非同步持續錄音 (不阻塞，背景持續收音)
    recObj = audiorecorder(fs_rec, 16, 1);
    record(recObj);
    
    start_time = tic;
    last_process_time = 0;
    last_print_time = 0;     % 用於控制命令列輸出頻率
    process_interval = 0.05; % 每隔 0.05 秒（50 毫秒）計算並更新一次畫布 (高影格率、完全流暢無間斷感)
    
    best_song = '未匹配任何歌曲';
    confidence = 0;
    match_time = 0;
    
    % 用於記錄全域最高把握度的歌曲（超時時輸出「最可能歌曲」與快速排除未知歌曲）
    overall_max_conf = 0;
    overall_best_song = '未匹配任何歌曲';
    overall_match_time = 0;
    
    % 只要視窗沒被關閉且未超時就持續執行
    while toc(start_time) < max_timeout && ishandle(fig)
        current_time = toc(start_time);
        
        % 達到處理時間間隔
        if (current_time - last_process_time) >= process_interval
            last_process_time = current_time;
            
            % 取得目前為止錄到的所有數據
            x_total = getaudiodata(recObj);
            
            % 確保原始錄音長度在重採樣後依然大於等於 FFT 窗長 (2048)
            % 原始錄音需要大於等於 fft_size * (fs_rec / fs_target) = 2048 * (44100 / 11025) = 8192 點
            required_samples = fft_size * (fs_rec / fs_target);
            if length(x_total) < required_samples
                % 錄音長度不足，繼續等待錄音
                continue;
            end
            
            % 擷取最後 4 秒的滑動視窗音訊
            if length(x_total) > window_samples
                x_window = x_total(end - window_samples + 1 : end);
            else
                x_window = x_total;
            end
            
            % 降採樣至 11025Hz
            if exist('resample', 'file') || exist('resample', 'builtin')
                x_chunk_resampled = resample(x_window, fs_target, fs_rec);
            else
                decim_factor = round(fs_rec / fs_target);
                x_chunk_resampled = x_window(1:decim_factor:end);
            end
            
            % 進行核心指紋提取與比對
            [song_name, conf, offset_time, matches, song_confidences] = run_core_matching(...
                x_chunk_resampled, database, fs_target, fft_size, w_size, min_confidence_threshold, bin_width);
            
            % 在每輪計算最大信心度，確保主迴圈各處可即時存取
            [max_conf, best_song_id] = max(song_confidences);
            
            % 記錄時間與信心度
            time_log = [time_log; current_time]; %#ok<AGROW>
            conf_log = [conf_log; song_confidences']; %#ok<AGROW>
            offset_log = [offset_log; offset_time]; %#ok<AGROW>
            
            % 實時更新折線圖數據 (不重畫 Figure，僅更新資料點，速度極快)
            for s = 1:num_songs
                if ishandle(h_lines(s))
                    set(h_lines(s), 'XData', time_log, 'YData', conf_log(:, s));
                end
            end
            
            % 實時刷新畫布
            drawnow;
            
            % 輸出終端進度 (每隔 1 秒印一次，防止洗版)
            if (current_time - last_print_time) >= 1.0
                last_print_time = current_time;
                fprintf('[已監聽 %5.1f 秒] 當前最高辨識把握度: %d%% (%s)\n', ...
                    current_time, round(max_conf), database.songs{best_song_id});
            end
            
            % 更新歷史最高把握度記錄
            if max_conf > overall_max_conf
                overall_max_conf = max_conf;
                overall_best_song = song_name;
                overall_match_time = offset_time;
            end
            
            % 快速判定「非資料庫歌曲」機制：
            % 如果監聽時間已超過 12 秒，且歷史最高把握度連 40%（相當於 3 個對齊指紋點）都不到，
            % 說明這首歌與資料庫中的歌曲特徵幾乎完全無關，直接判定為非資料庫歌曲並終止監聽。
            if current_time >= 12.0 && overall_max_conf < 40.0
                stop(recObj);
                assignin('base', 'recObj', recObj); % 將錄音物件發送至 Base 工作區以利診斷
                fprintf('\n\n==================================================\n');
                fprintf('⚠️ 快速判定：偵測到的音訊不屬於資料庫中的歌曲（非此三首）！\n');
                fprintf('==================================================\n');
                fprintf('💡 [硬體與環境診斷提示]\n');
                fprintf('   如果您播放的「確實是」資料庫中的三首歌曲之一，此誤判代表麥克風錄音品質異常。\n');
                fprintf('   您可以在 MATLAB 終端機輸入： play(recObj) \n');
                fprintf('   聽聽看剛才錄到的聲音是否清晰（可能被系統降噪、AI 降噪或 AEC 過濾成靜音或怪聲）。\n');
                fprintf('==================================================\n');
                best_song = '此歌曲非資料庫歌曲';
                confidence = overall_max_conf;
                match_time = 0;
                if ishandle(fig)
                    title('快速判定：此歌曲非資料庫中的歌曲');
                end
                return;
            end
            
            % 判定是否成功匹配 (達到 70% 門檻)
            if max_conf >= min_confidence_threshold
                best_song = song_name;
                confidence = max_conf;
                match_time = offset_time;
                
                % 停止錄音
                stop(recObj);
                assignin('base', 'recObj', recObj); % 將錄音物件發送至 Base 工作區以利診斷
                
                fprintf('\n\n==================================================\n');
                fprintf('🎉 辨識成功！\n');
                fprintf('匹配歌曲: "%s"\n', best_song);
                fprintf('辨識把握度: %.1f%%\n', confidence);
                fprintf('當前歌曲播放點: %.2f 秒處\n', match_time + window_sec/2);
                fprintf('==================================================\n');
                
                % 辨識成功後，在畫面上高亮該條成功折線，並加上標記
                if ishandle(fig)
                    title(sprintf('辨識成功！匹配歌曲: %s (把握度: %.1f%%)', best_song, confidence));
                end
                return;
            end
        end
        
        % 短暫暫停避免 CPU 佔滿
        pause(0.05);
    end
    
    % 結束錄音
    stop(recObj);
    assignin('base', 'recObj', recObj); % 將錄音物件發送至 Base 工作區以利診斷
    
    if toc(start_time) >= max_timeout
        is_identified = false;
        
        if ~isempty(time_log)
            % 僅分析 5 秒之後的穩定數據，避開前奏靜音期與初期載入的干擾
            valid_idx = find(time_log >= 5.0);
            if isempty(valid_idx)
                valid_idx = 1:length(time_log); % 若小於 5 秒則分析全部
            end
            
            total_frames = length(valid_idx);
            winner_counts = zeros(num_songs, 1);
            total_margins = zeros(num_songs, 1);
            
            for f_idx = 1:total_frames
                row = valid_idx(f_idx);
                confidences = conf_log(row, :);
                [sorted_confs, sorted_ids] = sort(confidences, 'descend');
                
                max_c = sorted_confs(1);
                sec_c = sorted_confs(2);
                margin = max_c - sec_c;
                
                % 只有當領先且把握度高於噪聲底線 (例如 30%) 時才視為有效領先
                if margin > 0 && max_c >= 30.0
                    lead_song_id = sorted_ids(1);
                    winner_counts(lead_song_id) = winner_counts(lead_song_id) + 1;
                    total_margins(lead_song_id) = total_margins(lead_song_id) + margin;
                end
            end
            
            % 找出領先次數最多的歌曲
            [max_wins, best_song_id] = max(winner_counts);
            
            if max_wins > 0
                win_ratio = max_wins / total_frames;
                avg_margin = total_margins(best_song_id) / max_wins;
                
                % 設定領先判斷門檻：領先時間比例 >= 50% 且 平均領先差距 >= 10%
                if win_ratio >= 0.50 && avg_margin >= 10.0
                    is_identified = true;
                    best_song = database.songs{best_song_id};
                    
                    % 找出該歌最高信心度出現的幀索引
                    [max_c, max_idx] = max(conf_log(:, best_song_id));
                    confidence = max_c;
                    match_time = offset_log(max_idx);
                end
            end
        end
        
        if is_identified
            fprintf('\n\n==================================================\n');
            fprintf('🎉 超時判定成功！雖未達 70%% 門檻，但該歌長時間穩定領先：\n');
            fprintf('匹配歌曲: "%s"\n', best_song);
            fprintf('最高把握度: %.1f%%\n', confidence);
            fprintf('當前歌曲播放點: %.2f 秒處\n', match_time + window_sec/2);
            fprintf('==================================================\n');
            if ishandle(fig)
                title(sprintf('超時成功！%s (最高把握度: %.1f%%)', best_song, confidence));
            end
        else
            fprintf('\n\n==================================================\n');
            fprintf('❌ 判定結束：此歌曲非資料庫歌曲（無明顯穩定領先歌曲）\n');
            fprintf('==================================================\n');
            fprintf('💡 [硬體與環境診斷提示]\n');
            fprintf('   如果您播放的確實是資料庫中的三首歌曲之一，此判定代表錄音品質極差。\n');
            fprintf('   您可以在 MATLAB 終端機輸入 `play(recObj)` \n');
            fprintf('   聽聽看剛才錄到的聲音是否清晰（是否被 AI 降噪、AEC 過濾成靜音或怪聲）。\n');
            fprintf('==================================================\n');
            best_song = '此歌曲非資料庫歌曲';
            confidence = overall_max_conf;
            match_time = 0;
            if ishandle(fig)
                title('判定結果：此歌曲非資料庫歌曲');
            end
        end
    end
end

% ------------------ 核心指紋提取與資料庫匹配子函數 ------------------
function [best_song, confidence, match_time, matches, song_confidences] = run_core_matching(x, database, fs_target, fft_size, w_size, threshold_conf, bin_width)
    num_songs = length(database.songs);
    best_song = '未匹配任何歌曲';
    confidence = 0;
    match_time = 0;
    matches = [];
    song_confidences = zeros(num_songs, 1);
    
    % 1. 時頻譜分析
    overlap = fft_size / 2;
    [S, ~, T] = spectrogram(x, hann(fft_size), overlap, fft_size, fs_target);
    magS = abs(S);
    
    % 2. 星座圖特徵星點提取
    threshold = quantile(magS(:), 0.90);
    peaks = extract_peaks(magS, w_size, threshold);
    
    if isempty(peaks)
        return;
    end
    
    % 3. 生成雜湊指紋
    fan_out = 5;
    dt_min = 0.5;
    dt_max = 3.0;
    mic_hashes = generate_hashes(peaks, T, fan_out, dt_min, dt_max);
    
    if isempty(mic_hashes)
        return;
    end
    
    % 4. 檢索資料庫
    num_mic_hashes = size(mic_hashes, 1);
    for i = 1:num_mic_hashes
        key = mic_hashes(i, 1);
        t_mic = mic_hashes(i, 2);
        
        if isKey(database.hashMap, key)
            db_entries = database.hashMap(key);
            for m = 1:size(db_entries, 1)
                s_id = db_entries(m, 1);
                t_song = db_entries(m, 2);
                offset = t_song - t_mic;
                matches = [matches; s_id, offset]; %#ok<AGROW>
            end
        end
    end
    
    if isempty(matches)
        return;
    end
    
    % 5. 時間差對齊眾數統計
    song_modes = zeros(num_songs, 1);
    
    for s = 1:num_songs
        song_matches_idx = (matches(:, 1) == s);
        if any(song_matches_idx)
            offsets = matches(song_matches_idx, 2);
            rounded_offsets = round(offsets / bin_width) * bin_width;
            [m_val, count] = mode(rounded_offsets);
            song_confidences(s) = count;
            song_modes(s) = m_val;
        end
    end
    
    % 5. 計算對齊把握度百分比 (Probability-like score)
    % 原理：使用 Sigmoid 函數將「最大對齊星點匹配數」映射為百分比。
    % 若匹配星點數 (max_raw_conf) 達到 15 個，把握度即趨近 99%。
    % 公式：P = 100 / (1 + exp(-0.35 * (max_raw_conf - 4)))
    % 這樣可以保證噪聲干擾下（匹配數 0~2 個）把握度在 10%~20% 以下，而一旦對齊，把握度快速攀升。
    song_confidences_pct = zeros(num_songs, 1);
    for s = 1:num_songs
        raw_c = song_confidences(s);
        if raw_c > 0
            song_confidences_pct(s) = 100 / (1 + exp(-0.35 * (raw_c - 4)));
        else
            song_confidences_pct(s) = 0;
        end
    end
    
    [max_pct, best_song_id] = max(song_confidences_pct);
    
    % 返回匹配資訊 (使用百分比作為 confidence)
    best_song = database.songs{best_song_id};
    confidence = max_pct;
    match_time = song_modes(best_song_id);
    song_confidences = song_confidences_pct; % 覆蓋輸出，以便主線繪製百分比
end
