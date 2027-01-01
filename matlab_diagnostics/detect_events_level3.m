function events = detect_events_level3(drilling_data, features_data, conn_mask, config)
% DETECT_EVENTS_LEVEL3 Level 3 Complication Detection (statistical voting).
%
% Uses offline/batch boolean-mask segmentation (ADR-0003) over multi-signal
% statistical anomaly votes (z-scores, rolling trends, NaN-safe MSE rise).
%
% Inputs:
%   drilling_data - struct with observed drilling time series (.time, .data)
%   features_data - struct with diagnostic features
%   conn_mask     - logical vector [Nx1], true during planned Connections
%   config        - optional configuration struct (defaults to get_default_config())
%
% Output:
%   events - table of Level 3 Detection intervals with columns:
%            start_time, end_time, start_md, event_type, level, confidence, description

    if nargin < 4 || isempty(config)
        config = get_default_config();
    end

    data = drilling_data.data;
    time = drilling_data.time;
    n_points = height(data);
    conn_mask = logical(conn_mask(:));
    is_drilling = ~conn_mask;

    p = config.detectors.level3;
    min_points = config.detectors.min_event_points;
    max_gap = config.detectors.max_gap_points;

    active_mask = is_drilling;
    warmup = min(n_points, p.warmup_points);
    if warmup > 0
        active_mask(1:warmup) = false;
    end

    event_list = {};

    %% Rule 1: Kick (multi-signal statistical voting with SPP drop)
    kick_pit = features_data.pit_volume_trend > p.kick_pit_trend;
    kick_gas = features_data.gas_zscore > p.kick_gas_zscore;
    kick_spp = features_data.spp_deviation < p.kick_spp_deviation;
    kick_ecd = features_data.ecd_vs_pp < p.kick_ecd_margin;

    kick_votes = double(kick_pit) + double(kick_gas) + double(kick_spp) + double(kick_ecd);
    kick_mask = active_mask & (kick_votes >= p.kick_min_votes);

    kick_segs = extract_event_segments(kick_mask, min_points, max_gap, conn_mask);
    for k = 1:size(kick_segs, 1)
        s = kick_segs(k, 1);
        e = kick_segs(k, 2);
        mean_votes = mean(kick_votes(s:e), 'omitnan') / 4.0;
        peak_pit = max(features_data.pit_volume_trend(s:e), [], 'omitnan');
        conf = min(0.88, max(0.55, 0.52 + 0.20 * mean_votes + min(0.16, peak_pit / 50.0)));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'kick', 'confidence', conf, ...
            'description', 'Level 3 statistical: multi-signal kick voting (pit, gas z-score, SPP drop, ECD margin)');
    end

    %% Rule 2: Mud Losses (sustained negative pit rate + multi-signal voting)
    loss_pit_drop = features_data.pit_volume_rate < p.loss_pit_rate;
    loss_spp_drop = features_data.spp_deviation < p.loss_spp_deviation;
    loss_fg = features_data.fg_vs_ecd < p.loss_fg_margin;

    loss_votes = double(loss_pit_drop) + double(loss_spp_drop) + double(loss_fg);
    loss_mask = active_mask & (features_data.pit_volume_rate < 0) & (loss_votes >= p.loss_min_votes);

    loss_segs = extract_event_segments(loss_mask, min_points, max_gap, conn_mask);
    for k = 1:size(loss_segs, 1)
        s = loss_segs(k, 1);
        e = loss_segs(k, 2);
        mean_votes = mean(loss_votes(s:e), 'omitnan') / 3.0;
        peak_rate = max(-features_data.pit_volume_rate(s:e), [], 'omitnan');
        conf = min(0.88, max(0.55, 0.52 + 0.20 * mean_votes + min(0.16, peak_rate / 5.0)));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'losses', 'confidence', conf, ...
            'description', 'Level 3 statistical: sustained pit loss rate with SPP/FG anomaly voting');
    end

    %% Rule 3: Pack-off (multi-signal statistical voting with NaN-safe local MSE check)
    pack_po = features_data.packoff_index > p.packoff_index;
    pack_spp = features_data.spp_trend > p.packoff_spp_trend;
    pack_tq = features_data.torque_zscore > p.packoff_torque_zscore;
    pack_rop = features_data.rop_trend < p.packoff_rop_trend;

    mse_rising = false(n_points, 1);
    mse_win = p.packoff_mse_window;
    for i = (mse_win + 1):n_points
        if active_mask(i) && isfinite(features_data.MSE(i))
            win_idx = (i - mse_win):(i - 1);
            win_mse = features_data.MSE(win_idx);
            win_mse = win_mse(is_drilling(win_idx) & isfinite(win_mse));
            if ~isempty(win_mse)
                mse_base = mean(win_mse, 'omitnan');
                if isfinite(mse_base) && mse_base > 0
                    mse_rising(i) = features_data.MSE(i) > mse_base * (1 + p.packoff_mse_rise);
                end
            end
        end
    end

    pack_votes = double(pack_po) + double(pack_spp) + double(pack_tq) + ...
        double(pack_rop) + double(mse_rising);
    pack_mask = active_mask & (pack_votes >= p.packoff_min_votes);

    pack_segs = extract_event_segments(pack_mask, min_points, max_gap, conn_mask);
    for k = 1:size(pack_segs, 1)
        s = pack_segs(k, 1);
        e = pack_segs(k, 2);
        mean_votes = mean(pack_votes(s:e), 'omitnan') / 5.0;
        peak_po = max(features_data.packoff_index(s:e), [], 'omitnan');
        conf = min(0.88, max(0.55, 0.52 + 0.22 * mean_votes + min(0.14, peak_po * 0.10)));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'packoff', 'confidence', conf, ...
            'description', 'Level 3 statistical: pack-off voting (Pack-off Index, SPP/ROP trends, Torque, NaN-safe MSE)');
    end

    %% Rule 4: Stuck Pipe (stationary non-connection ROP + statistical anomaly voting)
    stuck_rop = data.ROP < p.stuck_rop_max;
    stuck_hl = (features_data.hookload_zscore > p.stuck_hookload_zscore) | ...
               (features_data.hookload_deviation > p.stuck_hookload_deviation);
    stuck_drag = (abs(features_data.torque_zscore) > p.stuck_torque_zscore) | ...
                 (features_data.rop_trend < p.stuck_rop_trend);
    stuck_risk = (features_data.stuck_risk_index > p.stuck_index) | ...
                 (features_data.ecd_vs_pp > config.thresholds.diff_stick_margin);

    stuck_votes = double(stuck_rop) + double(stuck_hl) + double(stuck_drag) + double(stuck_risk);
    stuck_mask = active_mask & stuck_rop & (stuck_votes >= p.stuck_min_votes);

    stuck_min_pts = max(min_points, p.stuck_min_points);
    stuck_segs = extract_event_segments(stuck_mask, stuck_min_pts, max_gap, conn_mask);
    for k = 1:size(stuck_segs, 1)
        s = stuck_segs(k, 1);
        e = stuck_segs(k, 2);
        mean_votes = mean(stuck_votes(s:e), 'omitnan') / 4.0;
        conf = min(0.88, max(0.60, 0.58 + 0.25 * mean_votes));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'stuck', 'confidence', conf, ...
            'description', 'Level 3 statistical: stuck pipe voting (ROP=0, Hookload/Torque anomalies, risk index)');
    end

    events = build_detection_table(event_list, time, data.MD, 3);
end

function events = build_detection_table(event_list, time, md, level_num)
    if isempty(event_list)
        events = table( ...
            datetime.empty(0, 1), ...
            datetime.empty(0, 1), ...
            double.empty(0, 1), ...
            cell.empty(0, 1), ...
            double.empty(0, 1), ...
            double.empty(0, 1), ...
            cell.empty(0, 1), ...
            'VariableNames', {'start_time', 'end_time', 'start_md', ...
                              'event_type', 'level', 'confidence', 'description'});
        return;
    end

    n_events = numel(event_list);
    start_time_arr = NaT(n_events, 1);
    end_time_arr = NaT(n_events, 1);
    start_md_arr = zeros(n_events, 1);
    event_type_arr = cell(n_events, 1);
    level_arr = repmat(level_num, n_events, 1);
    confidence_arr = zeros(n_events, 1);
    description_arr = cell(n_events, 1);

    for i = 1:n_events
        evt = event_list{i};
        start_time_arr(i) = time(evt.start_idx);
        end_time_arr(i) = time(evt.end_idx);
        start_md_arr(i) = md(evt.start_idx);
        event_type_arr{i} = evt.type;
        confidence_arr(i) = evt.confidence;
        description_arr{i} = evt.description;
    end

    events = table(start_time_arr, end_time_arr, start_md_arr, event_type_arr, ...
        level_arr, confidence_arr, description_arr, ...
        'VariableNames', {'start_time', 'end_time', 'start_md', ...
                          'event_type', 'level', 'confidence', 'description'});
end
