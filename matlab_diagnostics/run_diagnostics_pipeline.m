function results = run_diagnostics_pipeline(config, opts)
% RUN_DIAGNOSTICS_PIPELINE Execute the single-pass drilling diagnostics pipeline.
%
% Syntax:
%   results = run_diagnostics_pipeline()
%   results = run_diagnostics_pipeline(config)
%   results = run_diagnostics_pipeline(config, opts)
%
% Inputs:
%   config - Configuration struct (defaults to get_default_config()).
%   opts   - Optional options struct with fields:
%       write_outputs  - logical, write CSV/MAT/TXT/PNG/JSON outputs to disk
%                        (default: true if output_dir is given, else false).
%       output_dir     - char/string, target directory for output artifacts
%                        (default: <repo_root>/output).
%       generate_plots - logical, generate diagnostic figures
%                        (default: same as write_outputs).
%       verbose        - logical, print progress messages (default: true).
%
% Output:
%   results - Struct containing simulation data, post-response diagnostic
%             physical parameters, complications, diagnostic features,
%             Level 1-3 detections, aggregated final events, post-diagnosis
%             evaluation metrics, report text, figure handles, and metadata.

    if nargin < 1 || isempty(config)
        config = get_default_config();
    end
    if nargin < 2 || isempty(opts)
        opts = struct();
    end

    opts = normalize_options(opts);

    % Propagate verbosity to sub-modules without mutating caller's config in results.config
    run_config = config;
    run_config.runtime.verbose = opts.verbose;

    % Seed RNG explicitly from configuration for deterministic runs
    if isfield(config, 'simulation') && isfield(config.simulation, 'random_seed') && ...
            ~isempty(config.simulation.random_seed)
        rng(config.simulation.random_seed, 'twister');
    end

    if opts.verbose
        fprintf('============================================\n');
        fprintf('DRILLING COMPLICATIONS DIAGNOSTICS PIPELINE\n');
        fprintf('============================================\n\n');
    end

    % Step 1: Formation model
    if opts.verbose
        fprintf('[1/13] Generating formation model...\n');
    end
    formations = generate_formation_model(opts.verbose);

    % Step 2: Synthetic drilling data
    if opts.verbose
        fprintf('[2/13] Generating synthetic drilling data...\n');
    end
    drilling_data = generate_synthetic_drilling(run_config, formations);

    % Step 3: Connection detection
    if opts.verbose
        fprintf('[3/13] Detecting pipe connections...\n');
    end
    [conn_mask, conn_table] = detect_connections(drilling_data, run_config);

    % Step 4: Simulation-stage physical state calculations (pre-response)
    if opts.verbose
        fprintf('[4/13] Calculating simulation-stage hydraulics, hole cleaning, and MSE...\n');
    end
    n_points = height(drilling_data.data);

    [~, sim_annular_velocity, ~, ~] = calculate_hydraulics( ...
        drilling_data, zeros(n_points, 1), run_config);

    [sim_cuttings_load, ~, sim_packoff_index] = calculate_hole_cleaning( ...
        drilling_data, sim_annular_velocity, run_config);

    [sim_ECD, ~, ~, ~] = calculate_hydraulics( ...
        drilling_data, sim_cuttings_load, run_config);

    drilling_data.data.ECD = sim_ECD;

    [sim_MSE, ~, ~] = calculate_mse(drilling_data, run_config, conn_mask);

    % Step 5: Physical complication triggers (simulator ground truth)
    if opts.verbose
        fprintf('[5/13] Evaluating complication triggers...\n');
    end
    complications = trigger_complications(drilling_data, sim_ECD, sim_cuttings_load, ...
        sim_packoff_index, sim_MSE, conn_mask, run_config);

    % Step 6: Sensor response (observed surface drilling channels)
    if opts.verbose
        fprintf('[6/13] Applying sensor responses...\n');
    end
    drilling_data = apply_sensor_response(drilling_data, complications, ...
        sim_ECD, sim_cuttings_load, sim_packoff_index, sim_MSE, conn_mask, run_config);

    % Step 7: Post-response diagnostic physics recomputation (ADR-0001)
    % Diagnostics recompute ECD, cuttings_load, packoff_index, and MSE strictly
    % from post-response observed drilling_data (never reusing pre-response arrays).
    if opts.verbose
        fprintf('[7/13] Recomputing diagnostic physics from post-response observed data...\n');
    end
    [~, annular_velocity, pressure_loss_annulus, ~] = calculate_hydraulics( ...
        drilling_data, zeros(n_points, 1), run_config);

    [cuttings_load, cleaning_efficiency, packoff_index] = calculate_hole_cleaning( ...
        drilling_data, annular_velocity, run_config);

    [ECD, ~, ~, cuttings_pressure_loss] = calculate_hydraulics( ...
        drilling_data, cuttings_load, run_config);

    drilling_data.data.ECD = ECD;

    [MSE, mse_axial, mse_rotational] = calculate_mse(drilling_data, run_config, conn_mask);

    % Step 8: Diagnostic features (strictly from observed/recomputed data)
    if opts.verbose
        fprintf('[8/13] Calculating diagnostic features...\n');
    end
    features_data = calculate_diagnostic_features(drilling_data, conn_mask, ...
        ECD, cuttings_load, packoff_index, MSE, run_config);

    % Step 9: Three-level detection (config-driven batch segmentation)
    if opts.verbose
        fprintf('[9/13] Running Level 1-3 detectors...\n');
    end
    events_L1 = detect_events_level1(drilling_data, features_data, conn_mask, run_config);
    events_L2 = detect_events_level2(drilling_data, features_data, conn_mask, run_config);
    events_L3 = detect_events_level3(drilling_data, features_data, conn_mask, run_config);

    % Step 10: Ground-truth-free aggregation (ADR-0001)
    if opts.verbose
        fprintf('[10/13] Aggregating detections...\n');
    end
    final_events = aggregate_detections(events_L1, events_L2, events_L3, features_data, run_config);

    % Step 11: Isolated post-diagnosis evaluation (ADR-0001)
    if opts.verbose
        fprintf('[11/13] Evaluating diagnostic events against simulator complications...\n');
    end
    evaluation = evaluate_detections(final_events, complications, run_config);

    % Step 12: Plots (optional)
    fig_handles = struct();
    if opts.generate_plots
        if opts.verbose
            fprintf('[12/13] Generating diagnostic plots...\n');
        end
        fig_handles = plot_diagnostics(drilling_data, features_data, final_events, ...
            conn_mask, ECD, cuttings_load, packoff_index, MSE, run_config);
    end

    % Step 13: Text report
    if opts.verbose
        fprintf('[13/13] Generating summary report...\n');
    end
    report_text = generate_report(drilling_data, final_events, conn_table, ...
        complications, evaluation, opts.verbose);

    % Assemble pipeline results struct
    results = struct();
    results.config = config;
    results.formations = formations;
    results.drilling_data = drilling_data;
    results.features_data = features_data;
    results.events_L1 = events_L1;
    results.events_L2 = events_L2;
    results.events_L3 = events_L3;
    results.final_events = final_events;
    results.evaluation = evaluation;
    results.conn_mask = conn_mask;
    results.conn_table = conn_table;
    results.complications = complications;
    results.ECD = ECD;
    results.annular_velocity = annular_velocity;
    results.pressure_loss_annulus = pressure_loss_annulus;
    results.cuttings_load = cuttings_load;
    results.cleaning_efficiency = cleaning_efficiency;
    results.packoff_index = packoff_index;
    results.cuttings_pressure_loss = cuttings_pressure_loss;
    results.MSE = MSE;
    results.mse_axial = mse_axial;
    results.mse_rotational = mse_rotational;
    results.report_text = report_text;
    results.fig_handles = fig_handles;
    results.output_dir = '';
    results.timestamp = datetime('now');

    % Persist outputs to disk (optional)
    if opts.write_outputs
        results.output_dir = opts.output_dir;
        write_pipeline_outputs(results, opts.output_dir, opts.verbose);
    end
end

function write_pipeline_outputs(results, output_dir, verbose)
    if verbose
        fprintf('Saving outputs to %s...\n', output_dir);
    end

    if ~exist(output_dir, 'dir')
        mkdir(output_dir);
    end

    drilling_data = results.drilling_data;
    features_data = results.features_data;
    final_events = results.final_events;
    fig_handles = results.fig_handles;
    report_text = results.report_text;

    % 1. Raw drilling data CSV
    raw_table = drilling_data.data;
    raw_table.Time = drilling_data.time;
    writetable(raw_table, fullfile(output_dir, 'raw_drilling_data.csv'));

    % 2. Diagnostic features CSV
    features_table = table();
    features_table.Time = drilling_data.time;
    fn = fieldnames(features_data);
    n_time = length(drilling_data.time);
    for i = 1:length(fn)
        field_val = features_data.(fn{i});
        if (isnumeric(field_val) || islogical(field_val)) && length(field_val) == n_time
            features_table.(fn{i}) = field_val(:);
        end
    end
    writetable(features_table, fullfile(output_dir, 'diagnostic_features.csv'));

    % 3. Detected events CSV
    if ~isempty(final_events)
        writetable(final_events, fullfile(output_dir, 'detected_events.csv'));
    else
        fid = fopen(fullfile(output_dir, 'detected_events.csv'), 'w');
        fprintf(fid, 'start_time,end_time,start_md,event_type,risk_score,confidence_level,severity,severity_score,explanation\n');
        fclose(fid);
    end

    % 4. MAT workspace file (exclude graphics handles)
    saved_results = rmfield(results, 'fig_handles');
    save_results_mat(fullfile(output_dir, 'drilling_diagnostics_results.mat'), saved_results);

    % 5. Text report
    fid = fopen(fullfile(output_dir, 'diagnostic_summary.txt'), 'w', 'n', 'UTF-8');
    fprintf(fid, '%s', report_text);
    fclose(fid);

    % 6. PNG plots
    try
        if isfield(fig_handles, 'timeseries') && ishandle(fig_handles.timeseries)
            print(fig_handles.timeseries, fullfile(output_dir, 'diagnostic_timeseries.png'), '-dpng', '-r150');
        end
    catch ME
        warning('Failed to save diagnostic_timeseries.png: %s', ME.message);
    end

    try
        if isfield(fig_handles, 'risk_timeline') && ishandle(fig_handles.risk_timeline)
            print(fig_handles.risk_timeline, fullfile(output_dir, 'risk_timeline.png'), '-dpng', '-r150');
        end
    catch ME
        warning('Failed to save risk_timeline.png: %s', ME.message);
    end

    % 7. JSON export for web integration
    try
        js = struct();
        js.timestamp = char(results.timestamp);
        if ~isempty(final_events)
            js.total_events = height(final_events);
            ea = [];
            for i = 1:height(final_events)
                e = struct();
                e.id = i;
                e.start_time = char(final_events.start_time(i));
                e.end_time = char(final_events.end_time(i));
                e.start_md = final_events.start_md(i);
                e.event_type = char(final_events.event_type(i));
                e.risk_score = final_events.risk_score(i);
                e.confidence_level = char(final_events.confidence_level(i));
                e.severity = char(final_events.severity(i));
                if ismember('severity_score', final_events.Properties.VariableNames)
                    e.severity_score = final_events.severity_score(i);
                end
                e.explanation = char(final_events.explanation(i));
                ea = [ea; e]; %#ok<AGROW>
            end
            js.events = ea;
        else
            js.total_events = 0;
            js.events = [];
        end
        try
            jt = jsonencode(js, 'PrettyPrint', true);
        catch
            jt = jsonencode(js);
        end
        fid = fopen(fullfile(output_dir, 'events_for_web.json'), 'w', 'n', 'UTF-8');
        fprintf(fid, '%s', jt);
        fclose(fid);
    catch ME
        warning('Failed to save events_for_web.json: %s', ME.message);
    end

    if verbose
        fprintf('\n============================================\n');
        fprintf('DIAGNOSTICS COMPLETE\n');
        fprintf('============================================\n');
        fprintf('Outputs saved to: %s\n', output_dir);
        fprintf('  raw_drilling_data.csv\n');
        fprintf('  diagnostic_features.csv\n');
        fprintf('  detected_events.csv\n');
        fprintf('  drilling_diagnostics_results.mat\n');
        fprintf('  diagnostic_summary.txt\n');
        fprintf('  diagnostic_timeseries.png\n');
        fprintf('  risk_timeline.png\n');
        fprintf('  events_for_web.json\n');
        fprintf('\nDetected events: %d\n', height(final_events));
        fprintf('============================================\n');
    end
end

function save_results_mat(mat_path, results) %#ok<INUSD>
    save(mat_path, 'results');
end

function normalized = normalize_options(opts)
    normalized = struct();

    has_output_dir = isfield(opts, 'output_dir') && ~isempty(opts.output_dir);
    if has_output_dir
        normalized.output_dir = char(opts.output_dir);
    else
        normalized.output_dir = fullfile(fileparts(mfilename('fullpath')), '..', 'output');
    end

    if isfield(opts, 'write_outputs') && ~isempty(opts.write_outputs)
        normalized.write_outputs = logical(opts.write_outputs);
    else
        normalized.write_outputs = has_output_dir;
    end

    if isfield(opts, 'generate_plots') && ~isempty(opts.generate_plots)
        normalized.generate_plots = logical(opts.generate_plots);
    else
        normalized.generate_plots = normalized.write_outputs;
    end

    if isfield(opts, 'verbose') && ~isempty(opts.verbose)
        normalized.verbose = logical(opts.verbose);
    else
        normalized.verbose = true;
    end
end
