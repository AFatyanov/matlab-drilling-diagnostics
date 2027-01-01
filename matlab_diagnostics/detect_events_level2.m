function events = detect_events_level2(drilling_data, features_data, conn_mask, config)
% DETECT_EVENTS_LEVEL2 Level 2 Complication Detection (engineering models).
%
% Uses offline/batch boolean-mask segmentation (ADR-0003) over engineering
% pressure margins (ECD vs PorePressure / FractureGradient) and hole-cleaning
% quantities recomputed from post-response observed drilling data.
%
% Inputs:
%   drilling_data - struct with observed drilling time series (.time, .data)
%   features_data - struct with diagnostic features
%   conn_mask     - logical vector [Nx1], true during planned Connections
%   config        - optional configuration struct (defaults to get_default_config())
%
% Output:
%   events - table of Level 2 Detection intervals with columns:
%            start_time, end_time, start_md, event_type, level, confidence, description

    if nargin < 4 || isempty(config)
        config = get_default_config();
    end

    data = drilling_data.data;
    time = drilling_data.time;
    n_points = height(data);
    conn_mask = logical(conn_mask(:));
    is_drilling = ~conn_mask;

    p = config.detectors.level2;
    min_points = config.detectors.min_event_points;
    max_gap = config.detectors.max_gap_points;

    active_mask = is_drilling;
    warmup = min(n_points, p.warmup_points);
    if warmup > 0
        active_mask(1:warmup) = false;
    end

    event_list = {};

    %% Rule 1: Kick (ECD approaches/drops below PorePressure + elevated Gas + pit gain)
    kick_mask = active_mask & ...
        (features_data.ecd_vs_pp < p.kick_ecd_margin) & ...
        (data.Gas > p.kick_gas) & ...
        (features_data.pit_volume_trend > p.kick_pit_trend);

    kick_segs = extract_event_segments(kick_mask, min_points, max_gap, conn_mask);
    for k = 1:size(kick_segs, 1)
        s = kick_segs(k, 1);
        e = kick_segs(k, 2);
        max_underbalance = max(max(0, -features_data.ecd_vs_pp(s:e)), [], 'omitnan');
        conf = min(0.95, max(0.65, 0.70 + max_underbalance * 0.6));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'kick', 'confidence', conf, ...
            'description', 'Level 2 engineering: low ECD-PP margin with gas rise and pit volume gain');
    end

    %% Rule 2: Mud Losses (ECD approaches/exceeds FractureGradient + pit volume drop)
    loss_mask = active_mask & ...
        (features_data.fg_vs_ecd < p.loss_fg_margin) & ...
        (features_data.pit_volume_trend < p.loss_pit_trend);

    loss_segs = extract_event_segments(loss_mask, min_points, max_gap, conn_mask);
    for k = 1:size(loss_segs, 1)
        s = loss_segs(k, 1);
        e = loss_segs(k, 2);
        max_overpressure = max(max(0, -features_data.fg_vs_ecd(s:e)), [], 'omitnan');
        conf = min(0.95, max(0.65, 0.70 + max_overpressure * 1.2));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'losses', 'confidence', conf, ...
            'description', 'Level 2 engineering: low FG-ECD margin with sustained pit volume drop');
    end

    %% Rule 3: Pack-off (elevated Pack-off Index + rising SPP trend + Torque spike + reduced ROP)
    packoff_mask = active_mask & ...
        (features_data.packoff_index > p.packoff_index) & ...
        (features_data.spp_trend > p.packoff_spp_trend) & ...
        (features_data.torque_zscore > p.packoff_torque_zscore) & ...
        (data.ROP < p.packoff_rop_max) & (data.ROP > 0);

    packoff_segs = extract_event_segments(packoff_mask, min_points, max_gap, conn_mask);
    for k = 1:size(packoff_segs, 1)
        s = packoff_segs(k, 1);
        e = packoff_segs(k, 2);
        peak_po = max(features_data.packoff_index(s:e), [], 'omitnan');
        conf = min(0.95, max(0.65, 0.65 + min(0.30, peak_po * 0.22)));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'packoff', 'confidence', conf, ...
            'description', 'Level 2 engineering: elevated Pack-off Index with rising SPP/Torque and falling ROP');
    end

    %% Rule 4: Stuck Pipe (mechanical pack-off sticking OR differential overbalance sticking)
    mech_stuck_mask = active_mask & ...
        (features_data.packoff_index > p.stuck_packoff_index) & ...
        (features_data.stuck_risk_index > p.stuck_index) & ...
        (data.ROP < p.stuck_rop_mech_max);

    diff_stuck_mask = active_mask & ...
        (features_data.ecd_vs_pp > config.thresholds.diff_stick_margin) & ...
        (data.ROP < p.stuck_rop_diff_max) & ...
        ((features_data.hookload_deviation > p.stuck_hookload_deviation) | ...
         (features_data.stuck_risk_index > p.stuck_index));

    stuck_mask = mech_stuck_mask | diff_stuck_mask;

    stuck_min_pts = max(min_points, p.stuck_min_points);
    stuck_segs = extract_event_segments(stuck_mask, stuck_min_pts, max_gap, conn_mask);
    for k = 1:size(stuck_segs, 1)
        s = stuck_segs(k, 1);
        e = stuck_segs(k, 2);
        peak_ob = max(max(0, features_data.ecd_vs_pp(s:e)), [], 'omitnan');
        peak_sr = max(features_data.stuck_risk_index(s:e), [], 'omitnan');
        conf = min(0.95, max(0.70, 0.72 + min(0.20, peak_ob * 0.5 + peak_sr * 0.05)));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'stuck', 'confidence', conf, ...
            'description', 'Level 2 engineering: stuck pipe indicators (overbalance/pack-off with stationary ROP)');
    end

    events = build_detection_table(event_list, time, data.MD, 2);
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
