function final_events = aggregate_detections(events_L1, events_L2, events_L3, features_data, config)
% AGGREGATE_DETECTIONS Merge Level 1-3 Detections into canonical Diagnostic Events.
%
% Strictly isolated from simulator Complication ground truth (ADR-0001).
% Merges transitively overlapping detections of the same canonical class,
% identifies detector levels from the explicit numeric `level` column,
% estimates observable Severity in [0, 1] solely from `features_data`, and
% computes Risk Score in [0, 100] from configured weights and thresholds.
%
% Syntax:
%   final_events = aggregate_detections(events_L1, events_L2, events_L3, features_data, config)
%
% Inputs:
%   events_L1     - Level 1 Detection table
%   events_L2     - Level 2 Detection table
%   events_L3     - Level 3 Detection table
%   features_data - observable diagnostic features struct (MUST NOT be a
%                   ground-truth complications table)
%   config        - optional configuration struct (defaults to get_default_config())
%
% Output:
%   final_events  - table of aggregated Diagnostic Events with columns:
%                   start_time, end_time, start_md, event_type, risk_score,
%                   confidence_level, severity, severity_score, explanation

    if nargin >= 4 && istable(features_data)
        error('aggregate_detections:GroundTruthForbidden', ...
            ['aggregate_detections must receive observable features_data struct, ' ...
             'never simulator complications ground truth (ADR-0001).']);
    end
    if nargin < 4 || isempty(features_data)
        features_data = struct();
    end
    if nargin < 5 || isempty(config)
        config = get_default_config();
    end

    % Concatenate non-empty detection tables
    parts = {};
    if istable(events_L1) && height(events_L1) > 0
        parts{end+1} = normalize_detection_table(events_L1, 1); %#ok<AGROW>
    end
    if istable(events_L2) && height(events_L2) > 0
        parts{end+1} = normalize_detection_table(events_L2, 2); %#ok<AGROW>
    end
    if istable(events_L3) && height(events_L3) > 0
        parts{end+1} = normalize_detection_table(events_L3, 3); %#ok<AGROW>
    end

    if isempty(parts)
        final_events = empty_final_events_table();
        return;
    end

    all_events = vertcat(parts{:});

    weights = config.risk.weights;
    risk_thresholds = config.risk.thresholds;
    if isfield(config.risk, 'confidence_thresholds') && numel(config.risk.confidence_thresholds) >= 2
        conf_thresholds = config.risk.confidence_thresholds;
    else
        conf_thresholds = [0.60, 0.75];
    end

    unique_types = unique(all_events.event_type, 'stable');
    merged_list = {};

    for t = 1:numel(unique_types)
        merged_type = unique_types{t};
        type_mask = strcmp(all_events.event_type, merged_type);
        type_events = all_events(type_mask, :);

        if isempty(type_events)
            continue;
        end

        % Sort chronologically by start_time, tie-breaking by end_time
        [~, order] = sortrows(table(type_events.start_time, type_events.end_time), [1, 2]);
        type_events = type_events(order, :);

        n_type = height(type_events);
        i = 1;
        while i <= n_type
            % Transitive interval-overlap clustering: expand cluster_end as intervals join
            overlapping = i;
            cluster_end = type_events.end_time(i);

            for j = (i + 1):n_type
                if type_events.start_time(j) <= cluster_end
                    overlapping(end+1, 1) = j; %#ok<AGROW>
                    if type_events.end_time(j) > cluster_end
                        cluster_end = type_events.end_time(j);
                    end
                else
                    break;
                end
            end

            merged_start = min(type_events.start_time(overlapping));
            merged_end = max(type_events.end_time(overlapping));
            merged_md = type_events.start_md(overlapping(1));

            % Aggregate Confidence per detector level using explicit numeric level column
            l1_mask = type_events.level(overlapping) == 1;
            l2_mask = type_events.level(overlapping) == 2;
            l3_mask = type_events.level(overlapping) == 3;

            l1_conf = mean_or_zero(type_events.confidence(overlapping(l1_mask)));
            l2_conf = mean_or_zero(type_events.confidence(overlapping(l2_mask)));
            l3_conf = mean_or_zero(type_events.confidence(overlapping(l3_mask)));

            active_levels = [];
            if any(l1_mask), active_levels(end+1) = 1; end %#ok<AGROW>
            if any(l2_mask), active_levels(end+1) = 2; end %#ok<AGROW>
            if any(l3_mask), active_levels(end+1) = 3; end %#ok<AGROW>

            % Estimate physical Severity in [0, 1] strictly from observable features
            [severity_score, evidence_str] = estimate_observable_severity( ...
                merged_type, merged_start, merged_end, features_data);

            % Compute weighted Risk Score on [0, 100]
            raw_risk = 100 * (weights(1) * l1_conf + ...
                              weights(2) * l2_conf + ...
                              weights(3) * l3_conf + ...
                              weights(4) * severity_score);
            risk_score = min(100.0, max(0.0, raw_risk));

            merged_confidence = mean(type_events.confidence(overlapping), 'omitnan');
            conf_level = classify_confidence(merged_confidence, conf_thresholds);
            severity_label = classify_risk_severity(risk_score, risk_thresholds);

            explanation = build_explanation(merged_type, active_levels, ...
                numel(overlapping), merged_confidence, severity_score, risk_score, evidence_str);

            merged_list{end+1} = struct( ... %#ok<AGROW>
                'start_time', merged_start, ...
                'end_time', merged_end, ...
                'start_md', merged_md, ...
                'event_type', merged_type, ...
                'risk_score', risk_score, ...
                'confidence_level', conf_level, ...
                'severity', severity_label, ...
                'severity_score', severity_score, ...
                'explanation', explanation);

            i = overlapping(end) + 1;
        end
    end

    if isempty(merged_list)
        final_events = empty_final_events_table();
        return;
    end

    n_events = numel(merged_list);
    start_time_arr = NaT(n_events, 1);
    end_time_arr = NaT(n_events, 1);
    start_md_arr = zeros(n_events, 1);
    event_type_arr = cell(n_events, 1);
    risk_score_arr = zeros(n_events, 1);
    confidence_level_arr = cell(n_events, 1);
    severity_arr = cell(n_events, 1);
    severity_score_arr = zeros(n_events, 1);
    explanation_arr = cell(n_events, 1);

    for k = 1:n_events
        evt = merged_list{k};
        start_time_arr(k) = evt.start_time;
        end_time_arr(k) = evt.end_time;
        start_md_arr(k) = evt.start_md;
        event_type_arr{k} = evt.event_type;
        risk_score_arr(k) = evt.risk_score;
        confidence_level_arr{k} = evt.confidence_level;
        severity_arr{k} = evt.severity;
        severity_score_arr(k) = evt.severity_score;
        explanation_arr{k} = evt.explanation;
    end

    final_events = table(start_time_arr, end_time_arr, start_md_arr, event_type_arr, ...
        risk_score_arr, confidence_level_arr, severity_arr, severity_score_arr, explanation_arr, ...
        'VariableNames', {'start_time', 'end_time', 'start_md', 'event_type', ...
                          'risk_score', 'confidence_level', 'severity', ...
                          'severity_score', 'explanation'});

    % Sort final Diagnostic Events chronologically
    [~, chrono_order] = sort(final_events.start_time);
    final_events = final_events(chrono_order, :);
end

function tbl = normalize_detection_table(tbl, default_level)
    if ~ismember('level', tbl.Properties.VariableNames)
        tbl.level = repmat(default_level, height(tbl), 1);
    end
    tbl = tbl(:, {'start_time', 'end_time', 'start_md', 'event_type', 'level', 'confidence', 'description'});
end

function tbl = empty_final_events_table()
    tbl = table( ...
        datetime.empty(0, 1), ...
        datetime.empty(0, 1), ...
        double.empty(0, 1), ...
        cell.empty(0, 1), ...
        double.empty(0, 1), ...
        cell.empty(0, 1), ...
        cell.empty(0, 1), ...
        double.empty(0, 1), ...
        cell.empty(0, 1), ...
        'VariableNames', {'start_time', 'end_time', 'start_md', 'event_type', ...
                          'risk_score', 'confidence_level', 'severity', ...
                          'severity_score', 'explanation'});
end

function val = mean_or_zero(vec)
    if isempty(vec)
        val = 0.0;
    else
        m = mean(vec, 'omitnan');
        if isfinite(m)
            val = m;
        else
            val = 0.0;
        end
    end
end

function [severity_score, evidence_str] = estimate_observable_severity( ...
    event_type, start_time, end_time, features_data)
% Compute physical intensity Severity in [0, 1] strictly from observable features.
    severity_score = 0.5;
    evidence_str = 'Observable feature window unavailable; using nominal severity.';

    if ~isstruct(features_data) || ~isfield(features_data, 'time') || isempty(features_data.time)
        return;
    end

    seg_mask = (features_data.time >= start_time) & (features_data.time <= end_time);
    if isfield(features_data, 'is_drilling') && numel(features_data.is_drilling) == numel(seg_mask)
        drilling_seg = seg_mask & logical(features_data.is_drilling(:));
        if any(drilling_seg)
            seg_mask = drilling_seg;
        end
    end

    if ~any(seg_mask)
        return;
    end

    switch event_type
        case 'kick'
            underbalance = safe_peak_pos(features_data, 'ecd_vs_pp', seg_mask, -1);
            pit_gain = safe_peak_pos(features_data, 'pit_volume_trend', seg_mask, 1);
            gas_z = safe_peak_pos(features_data, 'gas_zscore', seg_mask, 1);

            s_ub = min(1.0, underbalance / 0.30);
            s_pit = min(1.0, pit_gain / 10.0);
            s_gas = min(1.0, gas_z / 10.0);
            severity_score = min(1.0, max(0.0, 0.45 * s_ub + 0.35 * s_pit + 0.20 * s_gas));
            evidence_str = sprintf( ...
                'Observed kick evidence: max ECD underbalance %.3f g/cm^3, pit gain +%.2f m^3, gas z-score %.1f.', ...
                underbalance, pit_gain, gas_z);

        case 'losses'
            overpressure = safe_peak_pos(features_data, 'fg_vs_ecd', seg_mask, -1);
            pit_drop = safe_peak_pos(features_data, 'pit_volume_trend', seg_mask, -1);
            spp_drop = safe_peak_pos(features_data, 'spp_deviation', seg_mask, -1);

            s_fg = min(1.0, overpressure / 0.20);
            s_pit = min(1.0, pit_drop / 8.0);
            s_spp = min(1.0, spp_drop / 40.0);
            severity_score = min(1.0, max(0.0, 0.40 * s_fg + 0.35 * s_pit + 0.25 * s_spp));
            evidence_str = sprintf( ...
                'Observed mud losses evidence: max FG exceedance %.3f g/cm^3, pit drop -%.2f m^3, SPP drop -%.1f bar.', ...
                overpressure, pit_drop, spp_drop);

        case 'packoff'
            po_idx = safe_peak_pos(features_data, 'packoff_index', seg_mask, 1);
            spp_rise = safe_peak_pos(features_data, 'spp_deviation', seg_mask, 1);
            tq_z = safe_peak_pos(features_data, 'torque_zscore', seg_mask, 1);

            s_po = min(1.0, po_idx / 1.5);
            s_spp = min(1.0, spp_rise / 80.0);
            s_tq = min(1.0, tq_z / 4.0);
            severity_score = min(1.0, max(0.0, 0.45 * s_po + 0.30 * s_spp + 0.25 * s_tq));
            evidence_str = sprintf( ...
                'Observed pack-off evidence: peak Pack-off Index %.2f, SPP rise +%.1f bar, Torque z-score %.1f.', ...
                po_idx, spp_rise, tq_z);

        case 'stuck'
            hl_dev = safe_peak_pos(features_data, 'hookload_deviation', seg_mask, 1);
            hl_z = safe_peak_pos(features_data, 'hookload_zscore', seg_mask, 1);
            overbalance = safe_peak_pos(features_data, 'ecd_vs_pp', seg_mask, 1);
            stuck_idx = safe_peak_pos(features_data, 'stuck_risk_index', seg_mask, 1);

            s_hl = min(1.0, hl_dev / 20.0);
            s_hlz = min(1.0, hl_z / 4.0);
            s_ob = min(1.0, overbalance / 0.25);
            s_sr = min(1.0, stuck_idx / 2.0);
            severity_score = min(1.0, max(0.0, 0.35 * s_hl + 0.20 * s_hlz + 0.25 * s_ob + 0.20 * s_sr));
            evidence_str = sprintf( ...
                'Observed stuck pipe evidence: Hookload overpull +%.1f t (z=%.1f), ECD-PP overbalance %.3f g/cm^3.', ...
                hl_dev, hl_z, overbalance);

        otherwise
            severity_score = 0.5;
            evidence_str = sprintf('Observed diagnostic event of type %s.', event_type);
    end
end

function peak_val = safe_peak_pos(features_data, field_name, mask, sign_dir)
    peak_val = 0.0;
    if isfield(features_data, field_name)
        vec = features_data.(field_name);
        last_idx = find(mask, 1, 'last');
        if ~isempty(last_idx) && numel(vec) >= last_idx
            vals = sign_dir * double(vec(mask));
            vals = vals(isfinite(vals));
            if ~isempty(vals)
                peak_val = max(0.0, max(vals));
            end
        end
    end
end

function label = classify_confidence(conf, thresholds)
    if conf >= thresholds(2)
        label = 'high';
    elseif conf >= thresholds(1)
        label = 'medium';
    else
        label = 'low';
    end
end

function label = classify_risk_severity(risk_score, thresholds)
    if risk_score >= thresholds(3)
        label = 'critical';
    elseif risk_score >= thresholds(2)
        label = 'high';
    elseif risk_score >= thresholds(1)
        label = 'medium';
    else
        label = 'low';
    end
end

function explanation = build_explanation(event_type, active_levels, n_det, ...
    merged_conf, severity_score, risk_score, evidence_str)
    level_strs = arrayfun(@(x) sprintf('L%d', x), active_levels, 'UniformOutput', false);
    levels_joined = strjoin(level_strs, '+');
    explanation = sprintf( ...
        'Diagnostic Event (%s) from %d Detection(s) [%s]. Confidence: %.0f%%, Severity: %.2f, Risk Score: %.1f/100. %s', ...
        event_type, n_det, levels_joined, merged_conf * 100, severity_score, risk_score, evidence_str);
end
