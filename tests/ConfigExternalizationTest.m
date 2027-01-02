classdef ConfigExternalizationTest < matlab.unittest.TestCase
% CONFIGEXTERNALIZATIONTEST Tests for externalized configuration parameters in
% trigger_complications, detect_connections, plot_diagnostics, shared
% build_detection_table helper, and default seed=42 Evaluation Metric stability.

    properties (Access = private)
        RepoRoot char
    end

    methods (TestClassSetup)
        function locateRepoAndAddPath(testCase)
            test_dir = fileparts(mfilename('fullpath'));
            testCase.RepoRoot = fileparts(test_dir);
            addpath(fullfile(testCase.RepoRoot, 'matlab_diagnostics'));
        end
    end

    methods (Test)
        function testTriggerComplicationsUsesConfiguredTriggerParameters(testCase)
            config = get_default_config();
            testCase.verifyTrue(isfield(config, 'triggers'), ...
                'get_default_config must define config.triggers.');

            n = 70;
            [drilling_data, ecd, cuttings_load, packoff_index, mse, conn_mask] = ...
                createNominalTriggerState(n, config);

            % Pack-off interval at 12..22
            packoff_index(12:22) = 1.15;
            cuttings_load(12:22) = 1.15 * config.thresholds.cuttings_capacity_m3;
            drilling_data.data.SPP(12:22) = linspace(200, 240, 11)';
            drilling_data.data.Torque(12:22) = linspace(12, 16, 11)';
            drilling_data.data.ROP(12:22) = linspace(24, 10, 11)';

            % Mechanical sticking at 28..35
            packoff_index(28:35) = 1.40;
            cuttings_load(28:35) = 1.40 * config.thresholds.cuttings_capacity_m3;
            drilling_data.data.Torque(28:35) = 21.0;
            drilling_data.data.ROP(28:35) = 2.5;

            % Differential sticking at 42..50 (permeable via Gas = 2.0)
            ecd(42:50) = 1.32;
            drilling_data.data.PorePressure(42:50) = 1.08;
            drilling_data.data.ROP(42:50) = 0.2;
            drilling_data.data.RPM(42:50) = 2.0;
            drilling_data.data.Gas(42:50) = 2.0;

            % Baseline default config triggers all 3 types
            base_comps = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, config);
            testCase.verifyTrue(ismember('packoff', base_comps.type));
            testCase.verifyTrue(ismember('stuck_mechanical', base_comps.type));
            testCase.verifyTrue(ismember('stuck_differential', base_comps.type));

            % Safe fallback when config.triggers is omitted must match default output
            legacy_cfg = rmfield(config, 'triggers');
            legacy_comps = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, legacy_cfg);
            testCase.verifyEqual(legacy_comps, base_comps);

            % Tightening pack-off trend thresholds suppresses packoff
            cfg_po = config;
            cfg_po.triggers.packoff_spp_trend = 100.0;
            comps_po = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_po);
            testCase.verifyFalse(ismember('packoff', comps_po.type));

            cfg_po_tq = config;
            cfg_po_tq.triggers.packoff_torque_trend = 20.0;
            comps_po_tq = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_po_tq);
            testCase.verifyFalse(ismember('packoff', comps_po_tq.type));

            cfg_po_rop = config;
            cfg_po_rop.triggers.packoff_rop_trend = -50.0;
            comps_po_rop = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_po_rop);
            testCase.verifyFalse(ismember('packoff', comps_po_rop.type));

            % Tightening mechanical sticking thresholds suppresses stuck_mechanical
            cfg_sm_po = config;
            cfg_sm_po.triggers.stuck_mech_packoff_index = 2.0;
            comps_sm_po = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_sm_po);
            testCase.verifyFalse(ismember('stuck_mechanical', comps_sm_po.type));

            cfg_sm_tq = config;
            cfg_sm_tq.triggers.stuck_mech_torque_min = 30.0;
            comps_sm_tq = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_sm_tq);
            testCase.verifyFalse(ismember('stuck_mechanical', comps_sm_tq.type));

            cfg_sm_rop = config;
            cfg_sm_rop.triggers.stuck_mech_rop_max = 1.0;
            comps_sm_rop = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_sm_rop);
            testCase.verifyFalse(ismember('stuck_mechanical', comps_sm_rop.type));

            % Tightening differential sticking and gas/permeability thresholds suppresses stuck_differential
            cfg_sd_rop = config;
            cfg_sd_rop.triggers.stuck_diff_rop_max = 0.1;
            comps_sd_rop = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_sd_rop);
            testCase.verifyFalse(ismember('stuck_differential', comps_sd_rop.type));

            cfg_sd_rpm = config;
            cfg_sd_rpm.triggers.stuck_diff_rpm_max = 1.0;
            comps_sd_rpm = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_sd_rpm);
            testCase.verifyFalse(ismember('stuck_differential', comps_sd_rpm.type));

            cfg_sd_gas = config;
            cfg_sd_gas.triggers.permeable_gas_min = 5.0;
            comps_sd_gas = trigger_complications(drilling_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_sd_gas);
            testCase.verifyFalse(ismember('stuck_differential', comps_sd_gas.type));

            % Formation permeability fallback threshold controls stuck_differential when gas is low
            form_data = drilling_data;
            form_data.data.Gas(:) = 0.5;
            form_data.formations = table(2000, 3500, 0.7, ...
                'VariableNames', {'TopMD', 'BottomMD', 'PermeabilityIndex'});
            comps_perm_pass = trigger_complications(form_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, config);
            testCase.verifyTrue(ismember('stuck_differential', comps_perm_pass.type));

            cfg_perm_high = config;
            cfg_perm_high.triggers.permeable_index_min = 0.9;
            comps_perm_fail = trigger_complications(form_data, ecd, cuttings_load, ...
                packoff_index, mse, conn_mask, cfg_perm_high);
            testCase.verifyFalse(ismember('stuck_differential', comps_perm_fail.type));

            % Cooldown controls whether two separated kicks merge or remain distinct
            [kick_data, kick_ecd, kick_cl, kick_po, kick_mse, kick_conn] = ...
                createNominalTriggerState(60, config);
            kick_data.data.PorePressure(10:14) = 1.38;
            kick_data.data.PorePressure(25:29) = 1.38;

            cfg_short_cd = config;
            cfg_short_cd.triggers.cooldown_min = 30;
            comps_split = trigger_complications(kick_data, kick_ecd, kick_cl, ...
                kick_po, kick_mse, kick_conn, cfg_short_cd);
            testCase.verifyEqual(sum(strcmp(comps_split.type, 'kick')), 2);

            cfg_long_cd = config;
            cfg_long_cd.triggers.cooldown_min = 300;
            comps_merged = trigger_complications(kick_data, kick_ecd, kick_cl, ...
                kick_po, kick_mse, kick_conn, cfg_long_cd);
            testCase.verifyEqual(sum(strcmp(comps_merged.type, 'kick')), 1);

            % Persistence window controls whether intermittent points accumulate min_duration
            [win_data, win_ecd, win_cl, win_po, win_mse, win_conn] = ...
                createNominalTriggerState(40, config);
            % 4 kick samples spread over 7 indices: 12, 14, 16, 18
            win_data.data.PorePressure([12, 14, 16, 18]) = 1.38;

            cfg_wide_win = config;
            cfg_wide_win.triggers.window = 8;
            comps_wide = trigger_complications(win_data, win_ecd, win_cl, ...
                win_po, win_mse, win_conn, cfg_wide_win);
            testCase.verifyTrue(ismember('kick', comps_wide.type));

            cfg_narrow_win = config;
            cfg_narrow_win.triggers.window = 4;
            comps_narrow = trigger_complications(win_data, win_ecd, win_cl, ...
                win_po, win_mse, win_conn, cfg_narrow_win);
            testCase.verifyFalse(ismember('kick', comps_narrow.type));
        end

        function testDetectConnectionsUsesConfiguredThresholdsAndDefaults(testCase)
            config = get_default_config();
            testCase.verifyTrue(isfield(config, 'connections'), ...
                'get_default_config must define config.connections.');

            n = 40;
            [drilling_data, ~, ~, ~, ~, ~] = createNominalTriggerState(n, config);

            % Connection #1 at idx 10..11 with leading ramp-down at 9 and trailing recovery at 12..13
            drilling_data.data.RPM(9) = 45.0;        % 45 < 120 * 0.5 -> leading edge expands under default
            drilling_data.data.ROP(10:11) = 0.2;
            drilling_data.data.WOB(10:11) = 0.6;
            drilling_data.data.RPM(10:11) = 3.0;
            drilling_data.data.FlowRate(10:11) = 800.0; % 800 / 1800 = 0.444 < 0.6
            drilling_data.data.ROP(12:13) = 3.5;     % < 5.0 -> trailing edge expands under default

            % Connection #2 at idx 17..18 (gap of 3 samples after expanded end 13 -> merges if min_gap >= 4)
            drilling_data.data.ROP(17:18) = 0.2;
            drilling_data.data.WOB(17:18) = 0.6;
            drilling_data.data.RPM(17:18) = 3.0;
            drilling_data.data.FlowRate(17:18) = 800.0;

            % 1-arg default call matches 2-arg default config call and missing-field fallback
            [mask_1arg, tbl_1arg] = detect_connections(drilling_data);
            [mask_2arg, tbl_2arg] = detect_connections(drilling_data, config);
            [mask_legacy, tbl_legacy] = detect_connections(drilling_data, rmfield(config, 'connections'));
            testCase.verifyEqual(mask_2arg, mask_1arg);
            testCase.verifyEqual(tbl_2arg, tbl_1arg);
            testCase.verifyEqual(mask_legacy, mask_1arg);
            testCase.verifyEqual(tbl_legacy, tbl_1arg);
            testCase.verifyEqual(height(tbl_2arg), 1, ...
                'Default min_gap=4 should merge the two nearby Connection intervals.');

            % Tightening primary thresholds suppresses detection
            cfg_flow = config;
            cfg_flow.connections.flow_fraction = 0.30;
            [mask_flow, tbl_flow] = detect_connections(drilling_data, cfg_flow);
            testCase.verifyFalse(any(mask_flow));
            testCase.verifyEqual(height(tbl_flow), 0);

            cfg_rop = config;
            cfg_rop.connections.rop_max = 0.1;
            [mask_rop, ~] = detect_connections(drilling_data, cfg_rop);
            testCase.verifyFalse(any(mask_rop));

            cfg_wob = config;
            cfg_wob.connections.wob_max = 0.3;
            [mask_wob, ~] = detect_connections(drilling_data, cfg_wob);
            testCase.verifyFalse(any(mask_wob));

            cfg_rpm = config;
            cfg_rpm.connections.rpm_max = 1.0;
            [mask_rpm, ~] = detect_connections(drilling_data, cfg_rpm);
            testCase.verifyFalse(any(mask_rpm));

            % Leading and trailing edge expansion thresholds control boundary expansion
            cfg_no_expand = config;
            cfg_no_expand.connections.leading_rpm_ratio = 0.2; % 45 < 24 is false
            cfg_no_expand.connections.trailing_rop_max = 2.0;  % 3.5 < 2.0 is false
            cfg_no_expand.connections.min_gap = 1;
            [mask_no_exp, tbl_no_exp] = detect_connections(drilling_data, cfg_no_expand);
            testCase.verifyFalse(mask_no_exp(8));
            testCase.verifyFalse(mask_no_exp(9));
            testCase.verifyFalse(mask_no_exp(12));
            testCase.verifyFalse(mask_no_exp(13));
            testCase.verifyEqual(height(tbl_no_exp), 2, ...
                'Smaller min_gap must keep the two Connection intervals separate.');

            % Pipeline forwards config.connections to detect_connections
            pipe_cfg = get_default_config();
            pipe_cfg.simulation.random_seed = 42;
            pipe_cfg.scenario.enable_perturbations = false;
            opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', false);
            res_default = run_diagnostics_pipeline(pipe_cfg, opts);

            pipe_cfg_strict = pipe_cfg;
            pipe_cfg_strict.connections.flow_fraction = 0.01;
            res_strict = run_diagnostics_pipeline(pipe_cfg_strict, opts);
            testCase.verifyLessThan(sum(res_strict.conn_mask), sum(res_default.conn_mask), ...
                'run_diagnostics_pipeline must forward config to detect_connections.');
        end

        function testPlotDiagnosticsUsesConfiguredThresholdsForReferenceLines(testCase)
            testCase.addTeardown(@() close('all'));

            base_cfg = get_default_config();
            base_cfg.simulation.random_seed = 42;
            base_cfg.scenario.enable_perturbations = true;
            opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', false);
            res = run_diagnostics_pipeline(base_cfg, opts);

            % 8-argument backward-compatible call draws default threshold lines
            figs_default = plot_diagnostics(res.drilling_data, res.features_data, ...
                res.final_events, res.conn_mask, res.ECD, res.cuttings_load, ...
                res.packoff_index, res.MSE);

            po_line_def = findobj(figs_default.timeseries, 'Type', 'line', ...
                'DisplayName', 'Pack-off Threshold (1.0)');
            testCase.verifyNumElements(po_line_def, 1);
            testCase.verifyEqual(po_line_def.YData, [1.0, 1.0], 'AbsTol', 1e-12);

            med_def = findobj(figs_default.risk_timeline, 'Type', 'line', ...
                'DisplayName', 'Medium Threshold (40)');
            high_def = findobj(figs_default.risk_timeline, 'Type', 'line', ...
                'DisplayName', 'High Threshold (65)');
            crit_def = findobj(figs_default.risk_timeline, 'Type', 'line', ...
                'DisplayName', 'Critical Threshold (80)');
            testCase.verifyNumElements(med_def, 1);
            testCase.verifyNumElements(high_def, 1);
            testCase.verifyNumElements(crit_def, 1);
            testCase.verifyEqual(med_def.YData, [40, 40], 'AbsTol', 1e-12);
            testCase.verifyEqual(high_def.YData, [65, 65], 'AbsTol', 1e-12);
            testCase.verifyEqual(crit_def.YData, [80, 80], 'AbsTol', 1e-12);

            % 9-argument call with custom config draws updated threshold lines
            custom_cfg = base_cfg;
            custom_cfg.thresholds.packoff_index = 1.75;
            custom_cfg.risk.thresholds = [25, 55, 85];

            figs_custom = plot_diagnostics(res.drilling_data, res.features_data, ...
                res.final_events, res.conn_mask, res.ECD, res.cuttings_load, ...
                res.packoff_index, res.MSE, custom_cfg);

            po_line_cust = findobj(figs_custom.timeseries, 'Type', 'line', ...
                'DisplayName', 'Pack-off Threshold (1.75)');
            testCase.verifyNumElements(po_line_cust, 1, ...
                'Pack-off reference line must reflect config.thresholds.packoff_index.');
            testCase.verifyEqual(po_line_cust.YData, [1.75, 1.75], 'AbsTol', 1e-12);

            med_cust = findobj(figs_custom.risk_timeline, 'Type', 'line', ...
                'DisplayName', 'Medium Threshold (25)');
            high_cust = findobj(figs_custom.risk_timeline, 'Type', 'line', ...
                'DisplayName', 'High Threshold (55)');
            crit_cust = findobj(figs_custom.risk_timeline, 'Type', 'line', ...
                'DisplayName', 'Critical Threshold (85)');
            testCase.verifyNumElements(med_cust, 1);
            testCase.verifyNumElements(high_cust, 1);
            testCase.verifyNumElements(crit_cust, 1);
            testCase.verifyEqual(med_cust.YData, [25, 25], 'AbsTol', 1e-12);
            testCase.verifyEqual(high_cust.YData, [55, 55], 'AbsTol', 1e-12);
            testCase.verifyEqual(crit_cust.YData, [85, 85], 'AbsTol', 1e-12);

            % Pipeline forwards config to plot_diagnostics when generate_plots is true
            pipe_cfg = base_cfg;
            pipe_cfg.risk.thresholds = [30, 60, 88];
            pipe_opts = struct('write_outputs', false, 'generate_plots', true, 'verbose', false);
            pipe_res = run_diagnostics_pipeline(pipe_cfg, pipe_opts);

            crit_pipe = findobj(pipe_res.fig_handles.risk_timeline, 'Type', 'line', ...
                'DisplayName', 'Critical Threshold (88)');
            testCase.verifyNumElements(crit_pipe, 1, ...
                'run_diagnostics_pipeline must forward config to plot_diagnostics.');
            testCase.verifyEqual(crit_pipe.YData, [88, 88], 'AbsTol', 1e-12);
        end

        function testBuildDetectionTableSharedHelperUsedByAllThreeDetectors(testCase)
            helper_path = fullfile(testCase.RepoRoot, 'matlab_diagnostics', 'build_detection_table.m');
            testCase.verifyTrue(isfile(helper_path), ...
                'Shared helper matlab_diagnostics/build_detection_table.m must exist.');

            t0 = datetime('2026-06-01 00:00:00');
            time = t0 + minutes((0:9)' * 15);
            md = linspace(2000, 2090, 10)';

            % Empty event_list produces a typed 0x7 Detection table
            empty_tbl = build_detection_table({}, time, md, 2);
            expected_cols = {'start_time', 'end_time', 'start_md', ...
                             'event_type', 'level', 'confidence', 'description'};
            testCase.verifyTrue(istable(empty_tbl));
            testCase.verifyEqual(height(empty_tbl), 0);
            testCase.verifyEqual(empty_tbl.Properties.VariableNames, expected_cols);
            testCase.verifyTrue(isdatetime(empty_tbl.start_time));
            testCase.verifyTrue(isdatetime(empty_tbl.end_time));
            testCase.verifyTrue(iscell(empty_tbl.event_type));
            testCase.verifyTrue(iscell(empty_tbl.description));

            % Populated event_list populates timestamps, depth, level, confidence, and description
            evts = { ...
                struct('start_idx', 2, 'end_idx', 5, 'type', 'kick', ...
                       'confidence', 0.82, 'description', 'test kick'), ...
                struct('start_idx', 7, 'end_idx', 9, 'type', 'losses', ...
                       'confidence', 0.77, 'description', 'test losses')};
            tbl = build_detection_table(evts, time, md, 3);
            testCase.verifyEqual(height(tbl), 2);
            testCase.verifyEqual(tbl.start_time, [time(2); time(7)]);
            testCase.verifyEqual(tbl.end_time, [time(5); time(9)]);
            testCase.verifyEqual(tbl.start_md, [md(2); md(7)], 'AbsTol', 1e-12);
            testCase.verifyEqual(tbl.event_type, {'kick'; 'losses'});
            testCase.verifyEqual(tbl.level, [3; 3]);
            testCase.verifyEqual(tbl.confidence, [0.82; 0.77], 'AbsTol', 1e-12);
            testCase.verifyEqual(tbl.description, {'test kick'; 'test losses'});

            % None of the Level 1-3 detector files should define a duplicated local helper
            detector_files = {'detect_events_level1.m', 'detect_events_level2.m', 'detect_events_level3.m'};
            for k = 1:numel(detector_files)
                src = fileread(fullfile(testCase.RepoRoot, 'matlab_diagnostics', detector_files{k}));
                testCase.verifyEmpty(regexp(src, 'function\s+[^\n]*build_detection_table\s*\(', 'once'), ...
                    sprintf('%s must use shared build_detection_table.m instead of a local duplicate.', ...
                    detector_files{k}));
            end
        end

        function testDefaultSeed42BenchmarkProducesExactUnchangedEvaluationMetrics(testCase)
            config = get_default_config();
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = true;
            opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', false);

            results = run_diagnostics_pipeline(config, opts);

            testCase.verifyEqual(results.evaluation.overall.TP, 4);
            testCase.verifyEqual(results.evaluation.overall.FP, 0);
            testCase.verifyEqual(results.evaluation.overall.FN, 0);
            testCase.verifyEqual(results.evaluation.overall.Precision, 1.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.evaluation.overall.Recall, 1.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.evaluation.overall.F1, 1.0, 'AbsTol', 1e-12);

            canonical = {'kick', 'losses', 'packoff', 'stuck'};
            pt = results.evaluation.per_type;
            for k = 1:numel(canonical)
                idx = find(strcmp(pt.event_type, canonical{k}), 1, 'first');
                testCase.verifyNotEmpty(idx);
                testCase.verifyEqual(pt.TP(idx), 1);
                testCase.verifyEqual(pt.FP(idx), 0);
                testCase.verifyEqual(pt.FN(idx), 0);
                testCase.verifyEqual(pt.F1(idx), 1.0, 'AbsTol', 1e-12);
            end
        end
    end
end

function [drilling_data, ecd, cuttings_load, packoff_index, mse, conn_mask] = ...
    createNominalTriggerState(n, config)
    start_time = datetime('2026-06-01 00:00:00');
    time = start_time + minutes((0:n-1)' * config.simulation.dt_minutes);

    MD = linspace(2500, 2800, n)';
    TVD = MD * 0.95;
    ROP = repmat(22.0, n, 1);
    WOB = repmat(15.0, n, 1);
    RPM = repmat(120.0, n, 1);
    Torque = repmat(12.0, n, 1);
    Hookload = repmat(55.0, n, 1);
    SPP = repmat(210.0, n, 1);
    FlowRate = repmat(1800.0, n, 1);
    MudWeight = repmat(1.18, n, 1);
    ECD = repmat(1.26, n, 1);
    PitVolume = repmat(50.0, n, 1);
    Gas = repmat(0.8, n, 1);
    PorePressure = repmat(1.10, n, 1);
    FractureGradient = repmat(1.70, n, 1);

    drilling_data = struct();
    drilling_data.time = time;
    drilling_data.data = table(MD, TVD, ROP, WOB, RPM, Torque, Hookload, ...
        SPP, FlowRate, MudWeight, ECD, PitVolume, Gas, PorePressure, FractureGradient);

    ecd = ECD;
    cuttings_load = zeros(n, 1);
    packoff_index = zeros(n, 1);
    mse = repmat(700.0, n, 1);
    conn_mask = false(n, 1);
end
