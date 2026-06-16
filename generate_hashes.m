function hashes = generate_hashes(peaks, T, fan_out, dt_min, dt_max)
% generate_hashes: 將特徵星點配對並生成組合式雜湊指紋（Hash Keys）
%
% 輸入參數:
%   peaks  - Nx2 矩陣，星座圖的 [頻率索引, 時間索引]
%   T      - 時頻譜的時間軸向量 (秒)
%   fan_out- 配對因子（每個錨點最多與右側鄰近的多少個目標星點配對）
%   dt_min - 配對的最小時間間隔 (秒)
%   dt_max - 配對的最大時間間隔 (秒)
%
% 輸出參數:
%   hashes - Mx2 矩陣，每行代表一個指紋的 [雜湊值, 錨點時間偏移(秒)]

    num_peaks = size(peaks, 1);
    hashes = [];
    
    if num_peaks == 0
        return;
    end
    
    % 依時間索引對星點進行排序，加速後續搜尋
    [~, sort_idx] = sort(peaks(:, 2));
    sorted_peaks = peaks(sort_idx, :);
    
    for i = 1:num_peaks
        anchor_f = sorted_peaks(i, 1);
        anchor_t_idx = sorted_peaks(i, 2);
        anchor_t = T(anchor_t_idx);
        
        pairs_found = 0;
        
        % 搜尋右側（時間軸之後）的星點
        for j = (i + 1) : num_peaks
            target_f = sorted_peaks(j, 1);
            target_t_idx = sorted_peaks(j, 2);
            target_t = T(target_t_idx);
            
            dt = target_t - anchor_t;
            
            % 由於星點已按時間排序，一旦時間差超過最大配對範圍，即可提前結束本錨點的搜尋
            if dt > dt_max
                break;
            end
            
            if dt >= dt_min
                % 將時間差轉換為以 10 毫秒（10ms）為單位的整數 (0.5s 到 3.0s -> 50 到 300)
                dt_units = round(dt * 100);
                
                % 確保頻率與時間差在合理位元範圍內 (防止溢出)
                f_a = uint32(mod(anchor_f, 1024)); % 佔 10 bits (0-1023)
                f_b = uint32(mod(target_f, 1024)); % 佔 10 bits (0-1023)
                dt_val = uint32(mod(dt_units, 256));% 佔 8 bits (0-255)
                
                % 位元打包：f_a 移到高位(18-27 bit)，f_b 移到中位(8-17 bit)，dt_val 放在低位(0-7 bit)
                % 產生一個 28-bit 的唯一無正負號整數
                hash_key = bitshift(f_a, 18) + bitshift(f_b, 8) + dt_val;
                
                % 記錄此指紋的 雜湊碼 與 錨點時間戳 (時間對齊用)
                hashes = [hashes; double(hash_key), anchor_t]; %#ok<AGROW>
                
                pairs_found = pairs_found + 1;
                if pairs_found >= fan_out
                    break;
                end
            end
        end
    end
end
