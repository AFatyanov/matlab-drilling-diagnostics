function events = detect_events_level1(drilling_data, features_data, conn_mask, config)
% DETECT_EVENTS_LEVEL1 Level 1 Complication Detection (config-driven heuristics).
%
% Uses offline/batch boolean-mask segmentation (ADR-0003) over post-response
% observed drilling data and diagnostic features with planned Connections masked.
%
% Inputs:
%   drilling_data - struct with observed drilling time series (.time, .data)
%   features_data - struct with diagnostic features
%   conn_mask     - logical vector [Nx1], true during planned Connections
%   config        - optional configuration struct (defaults to get_default_config())
%
% Output:
%   events - table of Level 1 Detection intervals with columns:
%            start_time, end_time, start_md, event_type, level, confidence, description

    if nargin < 4 || isempty(config)
        config = get_default_config();
    end

    data = drilling_data.data;
    time = drilling_data.time;
    n_points = height(data);
    conn_mask = logical(conn_mask(:));
    is_drilling = ~conn_mask;

    p = config.detectors.level1;
    min_points = config.detectors.min_event_points;
    max_gap = config.detectors.max_gap_points;

    active_mask = is_drilling;
    warmup = min(n_points, p.warmup_points);
    if warmup > 0
        active_mask(1:warmup) = false;
    end

    event_list = {};

    %% Rule 1: Kick (pit volume gain + elevated gas + SPP drop from lighter influx)
    kick_mask = active_mask & ...
        (features_data.pit_volume_trend > p.kick_pit_trend) & ...
        (data.Gas > p.kick_gas) & ...
        (features_data.spp_deviation < p.kick_spp_deviation);

    kick_segs = extract_event_segments(kick_mask, min_points, max_gap, conn_mask);
    for k = 1:size(kick_segs, 1)
        s = kick_segs(k, 1);
        e = kick_segs(k, 2);
        peak_pit = max(features_data.pit_volume_trend(s:e), [], 'omitnan');
        conf = min(0.90, max(0.55, 0.60 + peak_pit / 15.0));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'kick', 'confidence', conf, ...
            'description', 'Level 1 heuristic: pit volume gain, elevated gas, and SPP drop');
    end

    %% Rule 2: Mud Losses (pit volume drop + SPP drop; input FlowRate not required)
    loss_mask = active_mask & ...
        (features_data.pit_volume_trend < p.loss_pit_trend) & ...
        (features_data.spp_deviation < p.loss_spp_deviation);

    loss_segs = extract_event_segments(loss_mask, min_points, max_gap, conn_mask);
    for k = 1:size(loss_segs, 1)
        s = loss_segs(k, 1);
        e = loss_segs(k, 2);
        peak_drop = max(-features_data.pit_volume_trend(s:e), [], 'omitnan');
        conf = min(0.90, max(0.55, 0.60 + peak_drop / 12.0));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'losses', 'confidence', conf, ...
            'description', 'Level 1 heuristic: sustained pit volume drop and SPP drop');
    end

    %% Rule 3: Pack-off (SPP rise + elevated Torque + reduced positive ROP)
    packoff_mask = active_mask & ...
        (features_data.spp_deviation > p.packoff_spp_deviation) & ...
        (features_data.torque_zscore > p.packoff_torque_zscore) & ...
        (data.ROP < p.packoff_rop_max) & (data.ROP > 0);

    packoff_segs = extract_event_segments(packoff_mask, min_points, max_gap, conn_mask);
    for k = 1:size(packoff_segs, 1)
        s = packoff_segs(k, 1);
        e = packoff_segs(k, 2);
        peak_tq = max(features_data.torque_zscore(s:e), [], 'omitnan');
        conf = min(0.90, max(0.55, 0.60 + peak_tq / 10.0));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'packoff', 'confidence', conf, ...
            'description', 'Level 1 heuristic: SPP rise, elevated torque, and reduced ROP');
    end

    %% Rule 4: Stuck Pipe (sustained non-connection ROP near zero + Hookload overpull)
    stuck_mask = active_mask & ...
        (data.ROP < p.stuck_rop_max) & ...
        ((features_data.hookload_zscore > p.stuck_hookload_zscore) | ...
         (features_data.hookload_deviation > p.stuck_hookload_deviation));

    stuck_min_pts = max(min_points, p.stuck_min_points);
    stuck_segs = extract_event_segments(stuck_mask, stuck_min_pts, max_gap, conn_mask);
    for k = 1:size(stuck_segs, 1)
        s = stuck_segs(k, 1);
        e = stuck_segs(k, 2);
        peak_hl = max(features_data.hookload_deviation(s:e), [], 'omitnan');
        conf = min(0.90, max(0.60, 0.68 + peak_hl / 80.0));
        event_list{end+1} = struct( ... %#ok<AGROW>
            'start_idx', s, 'end_idx', e, 'type', 'stuck', 'confidence', conf, ...
            'description', 'Level 1 heuristic: sustained non-connection ROP=0 with Hookload overpull');
    end

    events = build_detection_table(event_list, time, data.MD, 1);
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
