function summary = run_benchmark_suite(seeds, base_config)
% RUN_BENCHMARK_SUITE Run deterministic multi-seed Perturbed and Control benchmarks.
%
% Executes run_diagnostics_pipeline quietly and in memory across every seed in
% `seeds` for both the Perturbed Scenario (enable_perturbations = true) and the
% Control Scenario (enable_perturbations = false), returning per-seed records,
% micro-aggregated per-class and overall Evaluation Metrics, and total Control
% Scenario false positives.
%
% Syntax:
%   summary = run_benchmark_suite()
%   summary = run_benchmark_suite(seeds)
%   summary = run_benchmark_suite(seeds, base_config)
%
% Inputs:
%   seeds       - Non-empty finite real numeric vector of RNG seeds
%                 (default: 1:20).
%   base_config - Optional configuration struct
%                 (default: get_default_config()).
%
% Output:
%   summary - Struct with fields:
%       seeds     - Column vector of evaluated seeds.
%       n_seeds   - Number of evaluated seeds.
%       perturbed - Struct with fields:
%           per_seed - Table with columns:
%                      seed, complications, events, TP, FP, FN, Precision, Recall, F1.
%           per_type - Table across canonical classes with summed TP, FP, FN and
%                      micro-aggregated Precision, Recall, F1.
%           overall  - Struct with summed TP, FP, FN and micro-aggregated
%                      Precision, Recall, F1.
%       control   - Struct with fields:
%           per_seed            - Table with columns: seed, complications, events, FP.
%           total_complications - Total simulator Complications across all seeds.
%           total_fp            - Total Control Scenario false positives across all seeds.

    if nargin < 1 || isempty(seeds)
        seeds = 1:20;
    end
    if nargin < 2 || isempty(base_config)
        base_config = get_default_config();
    end

    if ~isnumeric(seeds) || ~isreal(seeds) || ~isvector(seeds) || ...
            isempty(seeds) || any(~isfinite(seeds))
        error('run_benchmark_suite:InvalidSeeds', ...
            'seeds must be a non-empty finite real numeric vector.');
    end
    if ~isstruct(base_config)
        error('run_benchmark_suite:InvalidConfig', ...
            'base_config must be a configuration struct.');
    end

    seeds = double(seeds(:));
    n_seeds = numel(seeds);

    canonical_types = {'kick', 'losses', 'packoff', 'stuck'};
    if isfield(base_config, 'evaluation') && isstruct(base_config.evaluation) && ...
            isfield(base_config.evaluation, 'canonical_types') && ...
            ~isempty(base_config.evaluation.canonical_types)
        canonical_types = cellstr(base_config.evaluation.canonical_types(:));
    else
        canonical_types = canonical_types(:);
    end

    type_names = canonical_types;
    type_tp = zeros(numel(type_names), 1);
    type_fp = zeros(numel(type_names), 1);
    type_fn = zeros(numel(type_names), 1);

    pert_complications = zeros(n_seeds, 1);
    pert_events = zeros(n_seeds, 1);
    pert_tp = zeros(n_seeds, 1);
    pert_fp = zeros(n_seeds, 1);
    pert_fn = zeros(n_seeds, 1);
    pert_prec = zeros(n_seeds, 1);
    pert_rec = zeros(n_seeds, 1);
    pert_f1 = zeros(n_seeds, 1);

    ctrl_complications = zeros(n_seeds, 1);
    ctrl_events = zeros(n_seeds, 1);
    ctrl_fp = zeros(n_seeds, 1);

    opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', false);

    for i = 1:n_seeds
        seed = seeds(i);

        % Perturbed Scenario run
        pert_cfg = base_config;
        pert_cfg.simulation.random_seed = seed;
        pert_cfg.scenario.enable_perturbations = true;
        pert_res = run_diagnostics_pipeline(pert_cfg, opts);

        pert_complications(i) = height(pert_res.complications);
        pert_events(i) = height(pert_res.final_events);
        pert_tp(i) = pert_res.evaluation.overall.TP;
        pert_fp(i) = pert_res.evaluation.overall.FP;
        pert_fn(i) = pert_res.evaluation.overall.FN;
        pert_prec(i) = pert_res.evaluation.overall.Precision;
        pert_rec(i) = pert_res.evaluation.overall.Recall;
        pert_f1(i) = pert_res.evaluation.overall.F1;

        seed_pt = pert_res.evaluation.per_type;
        for r = 1:height(seed_pt)
            cls = char(seed_pt.event_type{r});
            idx = find(strcmp(type_names, cls), 1);
            if isempty(idx)
                type_names{end+1, 1} = cls; %#ok<AGROW>
                type_tp(end+1, 1) = 0; %#ok<AGROW>
                type_fp(end+1, 1) = 0; %#ok<AGROW>
                type_fn(end+1, 1) = 0; %#ok<AGROW>
                idx = numel(type_names);
            end
            type_tp(idx) = type_tp(idx) + seed_pt.TP(r);
            type_fp(idx) = type_fp(idx) + seed_pt.FP(r);
            type_fn(idx) = type_fn(idx) + seed_pt.FN(r);
        end

        % Control Scenario run
        ctrl_cfg = base_config;
        ctrl_cfg.simulation.random_seed = seed;
        ctrl_cfg.scenario.enable_perturbations = false;
        ctrl_res = run_diagnostics_pipeline(ctrl_cfg, opts);

        ctrl_complications(i) = height(ctrl_res.complications);
        ctrl_events(i) = height(ctrl_res.final_events);
        ctrl_fp(i) = ctrl_res.evaluation.overall.FP;
    end

    n_types = numel(type_names);
    type_prec = zeros(n_types, 1);
    type_rec = zeros(n_types, 1);
    type_f1 = zeros(n_types, 1);
    for t = 1:n_types
        [type_prec(t), type_rec(t), type_f1(t)] = compute_prf(type_tp(t), type_fp(t), type_fn(t));
    end

    overall_tp = sum(type_tp);
    overall_fp = sum(type_fp);
    overall_fn = sum(type_fn);
    [overall_prec, overall_rec, overall_f1] = compute_prf(overall_tp, overall_fp, overall_fn);

    perturbed = struct();
    perturbed.per_seed = table( ...
        seeds, pert_complications, pert_events, pert_tp, pert_fp, pert_fn, ...
        pert_prec, pert_rec, pert_f1, ...
        'VariableNames', {'seed', 'complications', 'events', 'TP', 'FP', 'FN', 'Precision', 'Recall', 'F1'});
    perturbed.per_type = table( ...
        type_names, type_tp, type_fp, type_fn, type_prec, type_rec, type_f1, ...
        'VariableNames', {'event_type', 'TP', 'FP', 'FN', 'Precision', 'Recall', 'F1'});
    perturbed.overall = struct( ...
        'TP', overall_tp, ...
        'FP', overall_fp, ...
        'FN', overall_fn, ...
        'Precision', overall_prec, ...
        'Recall', overall_rec, ...
        'F1', overall_f1);

    control = struct();
    control.per_seed = table( ...
        seeds, ctrl_complications, ctrl_events, ctrl_fp, ...
        'VariableNames', {'seed', 'complications', 'events', 'FP'});
    control.total_complications = sum(ctrl_complications);
    control.total_fp = sum(ctrl_fp);

    summary = struct( ...
        'seeds', seeds, ...
        'n_seeds', n_seeds, ...
        'perturbed', perturbed, ...
        'control', control);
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
