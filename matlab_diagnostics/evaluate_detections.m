function evaluation = evaluate_detections(final_events, complications, config)
% EVALUATE_DETECTIONS Evaluate Diagnostic Events against simulator Complications.
%
% Runs strictly post-diagnosis (ADR-0001). Matches predicted Diagnostic Event
% intervals against ground-truth Complication intervals per canonical class
% using deterministic 1-to-1 greedy interval-overlap matching with configurable
% time tolerance.
%
% Syntax:
%   evaluation = evaluate_detections(final_events, complications)
%   evaluation = evaluate_detections(final_events, complications, config)
%
% Inputs:
%   final_events  - table of aggregated Diagnostic Events
%   complications - table of simulator Complication ground-truth records
%   config        - optional configuration struct (defaults to get_default_config())
%
% Output:
%   evaluation - struct with fields:
%       per_type          - table with columns:
%                           event_type, TP, FP, FN, Precision, Recall, F1
%       overall           - struct with micro-averaged TP, FP, FN, Precision, Recall, F1
%       matches           - table of matched (event_type, pred_idx, gt_idx, overlap_minutes)
%       tolerance_steps   - configured tolerance in sampling steps
%       tolerance_minutes - effective time tolerance in minutes
%
% Notes:
%   - Internal simulator sticking subtypes ('stuck_mechanical', 'stuck_differential')
%     are mapped to canonical class 'stuck'.
%   - Zero-division edge cases (e.g. Control Scenario with TP=FP=FN=0) return 0.0
%     so all Precision, Recall, and F1 values remain finite in [0, 1].

    if nargin < 3 || isempty(config)
        config = get_default_config();
    end

    dt_minutes = 15;
    if isfield(config, 'simulation') && isfield(config.simulation, 'dt_minutes') && ...
            ~isempty(config.simulation.dt_minutes)
        dt_minutes = config.simulation.dt_minutes;
    end

    tolerance_steps = 2;
    canonical_types = {'kick', 'losses', 'packoff', 'stuck'};
    if isfield(config, 'evaluation') && isstruct(config.evaluation)
        if isfield(config.evaluation, 'tolerance_steps') && ~isempty(config.evaluation.tolerance_steps)
            tolerance_steps = config.evaluation.tolerance_steps;
        end
        if isfield(config.evaluation, 'canonical_types') && ~isempty(config.evaluation.canonical_types)
            canonical_types = config.evaluation.canonical_types;
        end
    end

    tolerance_minutes = tolerance_steps * dt_minutes;
    tolerance_dur = minutes(tolerance_minutes);

    % Extract normalized prediction arrays
    [pred_starts, pred_ends, pred_types] = extract_intervals(final_events, 'event_type');
    [gt_starts, gt_ends, gt_types] = extract_intervals(complications, 'type');

    % Collect canonical classes plus any additional classes present in inputs
    all_types = canonical_types(:)';
    observed_types = unique([pred_types; gt_types], 'stable');
    for k = 1:numel(observed_types)
        if ~any(strcmp(all_types, observed_types{k}))
            all_types{end+1} = observed_types{k}; %#ok<AGROW>
        end
    end

    n_types = numel(all_types);
    tp_arr = zeros(n_types, 1);
    fp_arr = zeros(n_types, 1);
    fn_arr = zeros(n_types, 1);
    prec_arr = zeros(n_types, 1);
    rec_arr = zeros(n_types, 1);
    f1_arr = zeros(n_types, 1);

    match_types = cell(0, 1);
    match_pred_idx = zeros(0, 1);
    match_gt_idx = zeros(0, 1);
    match_overlap_min = zeros(0, 1);

    for t = 1:n_types
        cls = all_types{t};
        p_indices = find(strcmp(pred_types, cls));
        g_indices = find(strcmp(gt_types, cls));

        n_pred = numel(p_indices);
        n_gt = numel(g_indices);

        if n_pred == 0 || n_gt == 0
            tp = 0;
            fp = n_pred;
            fn = n_gt;
        else
            % Build candidate matches within tolerance:
            %   pred_start <= gt_end + tol  AND  pred_end >= gt_start - tol
            cand_rows = zeros(0, 5); % [neg_overlap_sec, neg_iou, mid_dist_sec, local_p, local_g]
            cand_overlap_min = zeros(0, 1);

            for ip = 1:n_pred
                pi_idx = p_indices(ip);
                p_s = pred_starts(pi_idx);
                p_e = pred_ends(pi_idx);
                p_mid = p_s + (p_e - p_s) / 2;

                for ig = 1:n_gt
                    gi_idx = g_indices(ig);
                    g_s = gt_starts(gi_idx);
                    g_e = gt_ends(gi_idx);

                    if p_s <= (g_e + tolerance_dur) && p_e >= (g_s - tolerance_dur)
                        raw_overlap_sec = seconds(min(p_e, g_e) - max(p_s, g_s));
                        pos_overlap_sec = max(0, raw_overlap_sec);
                        union_sec = max(eps, seconds(max(p_e, g_e) - min(p_s, g_s)));
                        iou = pos_overlap_sec / union_sec;

                        g_mid = g_s + (g_e - g_s) / 2;
                        mid_dist_sec = abs(seconds(p_mid - g_mid));

                        cand_rows(end+1, :) = [-pos_overlap_sec, -iou, mid_dist_sec, ip, ig]; %#ok<AGROW>
                        cand_overlap_min(end+1, 1) = raw_overlap_sec / 60; %#ok<AGROW>
                    end
                end
            end

            used_pred = false(n_pred, 1);
            used_gt = false(n_gt, 1);
            tp = 0;

            if ~isempty(cand_rows)
                [~, order] = sortrows(cand_rows, [1, 2, 3, 4, 5]);
                for k = 1:numel(order)
                    r = order(k);
                    ip = cand_rows(r, 4);
                    ig = cand_rows(r, 5);
                    if ~used_pred(ip) && ~used_gt(ig)
                        used_pred(ip) = true;
                        used_gt(ig) = true;
                        tp = tp + 1;

                        match_types{end+1, 1} = cls; %#ok<AGROW>
                        match_pred_idx(end+1, 1) = p_indices(ip); %#ok<AGROW>
                        match_gt_idx(end+1, 1) = g_indices(ig); %#ok<AGROW>
                        match_overlap_min(end+1, 1) = cand_overlap_min(r); %#ok<AGROW>
                    end
                end
            end

            fp = n_pred - tp;
            fn = n_gt - tp;
        end

        [precision, recall, f1] = compute_prf(tp, fp, fn);

        tp_arr(t) = tp;
        fp_arr(t) = fp;
        fn_arr(t) = fn;
        prec_arr(t) = precision;
        rec_arr(t) = recall;
        f1_arr(t) = f1;
    end

    per_type = table(all_types(:), tp_arr, fp_arr, fn_arr, prec_arr, rec_arr, f1_arr, ...
        'VariableNames', {'event_type', 'TP', 'FP', 'FN', 'Precision', 'Recall', 'F1'});

    overall_tp = sum(tp_arr);
    overall_fp = sum(fp_arr);
    overall_fn = sum(fn_arr);
    [overall_prec, overall_rec, overall_f1] = compute_prf(overall_tp, overall_fp, overall_fn);

    overall = struct( ...
        'TP', overall_tp, ...
        'FP', overall_fp, ...
        'FN', overall_fn, ...
        'Precision', overall_prec, ...
        'Recall', overall_rec, ...
        'F1', overall_f1);

    matches = table(match_types, match_pred_idx, match_gt_idx, match_overlap_min, ...
        'VariableNames', {'event_type', 'pred_idx', 'gt_idx', 'overlap_minutes'});

    evaluation = struct( ...
        'per_type', per_type, ...
        'overall', overall, ...
        'matches', matches, ...
        'tolerance_steps', tolerance_steps, ...
        'tolerance_minutes', tolerance_minutes);
end

function [starts, ends, canonical_types] = extract_intervals(tbl, type_col)
    if isempty(tbl) || ~istable(tbl) || height(tbl) == 0
        starts = datetime.empty(0, 1);
        ends = datetime.empty(0, 1);
        canonical_types = cell(0, 1);
        return;
    end

    starts = tbl.start_time(:);
    ends = tbl.end_time(:);
    raw_types = tbl.(type_col);
    if isstring(raw_types)
        raw_types = cellstr(raw_types);
    elseif iscategorical(raw_types)
        raw_types = cellstr(raw_types);
    end

    n = numel(raw_types);
    canonical_types = cell(n, 1);
    for i = 1:n
        canonical_types{i} = canonicalize_event_type(raw_types{i});
    end
end

function canonical = canonicalize_event_type(raw_type)
    t = lower(strtrim(char(raw_type)));
    if strcmp(t, 'stuck_mechanical') || strcmp(t, 'stuck_differential')
        canonical = 'stuck';
    else
        canonical = t;
    end
end

function [precision, recall, f1] = compute_prf(tp, fp, fn)
    if (tp + fp) > 0
        precision = tp / (tp + fp);
    else
        precision = 0.0;
    end

    if (tp + fn) > 0
        recall = tp / (tp + fn);
    else
        recall = 0.0;
    end

    denom = 2 * tp + fp + fn;
    if denom > 0
        f1 = (2 * tp) / denom;
    else
        f1 = 0.0;
    end
end
