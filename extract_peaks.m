function peaks = extract_peaks(magS, w_size, threshold)
% extract_peaks: 在時頻譜中尋找局部最大值（星座圖特徵星點）
%
% 輸入參數:
%   magS      - 時頻譜振幅矩陣 (FreqBins x TimeFrames)
%   w_size    - 網格半徑大小（在 (2*w_size+1)x(2*w_size+1) 的鄰域內尋找最大值）
%   threshold - 能量門檻值（小於此門檻的頻點不視為特徵點）
%
% 輸出參數:
%   peaks     - Nx2 矩陣，每行代表一個星點的 [頻率索引, 時間索引]

    [num_freq, num_time] = size(magS);
    peaks = [];
    
    % 逐點掃描時頻矩陣（避開邊緣）
    for t = (w_size + 1) : (num_time - w_size)
        for f = (w_size + 1) : (num_freq - w_size)
            val = magS(f, t);
            
            % 只有大於設定門檻值的點才進行局部最大值判斷
            if val > threshold
                % 提取當前點周圍的本地網格
                neighborhood = magS(f - w_size : f + w_size, t - w_size : t + w_size);
                
                % 判斷當前點是否為該網格內的唯一最大值 (Local Maxima)
                if val == max(neighborhood(:))
                    peaks = [peaks; f, t]; %#ok<AGROW>
                end
            end
        end
    end
end
