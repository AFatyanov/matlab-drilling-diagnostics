classdef DetectorsAndIsolationTest < matlab.unittest.TestCase
% DETECTORSANDISOLATIONTEST Unit tests for NaN-safe diagnostic features,
% config-driven Level 1-3 boolean-mask detectors, and ground-truth-free aggregation.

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
        function testDiagnosticFeaturesAreNanSafeAndHaveCorrectRiskIndexSigns(testCase)
            config = get_default_config();
            n = 90;
            [drilling_data, ecd, cuttings_load, packoff_index, mse, conn_mask] = ...
                createNominalDataset(n, config);

            % Inject NaNs into drilling samples inside rolling windows
            drilling_data.data.PitVolume(25) = NaN;
            drilling_data.data.Gas(26) = NaN;
            drilling_data.data.SPP(27) = NaN;
            drilling_data.data.Torque(28) = NaN;
            drilling_data.data.Hookload(29) = NaN;
            drilling_data.data.ROP(30) = NaN;
            drilling_data.data.FlowRate(31) = NaN;
            mse(25:27) = NaN;

            % Positive kick signature at idx 45..50: PitVolume rises, Gas rises, ECD < PP
            drilling_data.data.PitVolume(45:50) = 56.0;
            drilling_data.data.Gas(45:50) = 8.0;
            ecd(45:50) = 1.00; % PP = 1.10 -> ecd_vs_pp = -0.10

            % Negative losses signature at idx 65..70: PitVolume drops, Gas drops below baseline, ECD > FG
            drilling_data.data.PitVolume(65:70) = 44.0;
            drilling_data.data.Gas(65:70) = 0.2;
            drilling_data.data.FractureGradient(65:70) = 1.15; % ECD = 1.26 -> fg_vs_ecd = -0.11

            lastwarn('');
            features = calculate_diagnostic_features(drilling_data, conn_mask, ...
                ecd, cuttings_load, packoff_index, mse, config);
            [warn_msg, ~] = lastwarn;
            testCase.verifyEmpty(warn_msg, ...
                sprintf('Unexpected warning during feature calculation with NaNs: %s', warn_msg));

            % Valid drilling samples after injected NaNs must remain finite
            testCase.verifyTrue(isfinite(features.pit_volume_trend(35)));
            testCase.verifyTrue(isfinite(features.gas_zscore(35)));
            testCase.verifyTrue(isfinite(features.spp_deviation(35)));
            testCase.verifyTrue(isfinite(features.spp_trend(35)));
            testCase.verifyTrue(isfinite(features.torque_zscore(35)));
            testCase.verifyTrue(isfinite(features.hookload_zscore(35)));
            testCase.verifyTrue(isfinite(features.rop_trend(35)));
            testCase.verifyTrue(isfinite(features.flow_deviation(35)));

            % Kick interval: positive pit gain + gas spike -> kick_risk_index high, loss_risk_index == 0
            testCase.verifyGreaterThan(features.pit_volume_trend(47), 3.0);
            testCase.verifyGreaterThan(features.kick_risk_index(47), 2.0);
            testCase.verifyEqual(features.loss_risk_index(47), 0.0, 'AbsTol', 1e-12, ...
                'Positive pit gain (kick) must not inflate loss_risk_index.');

            % Losses interval: negative pit drop + low gas -> loss_risk_index high, kick_risk_index == 0
            testCase.verifyLessThan(features.pit_volume_trend(67), -3.0);
            testCase.verifyGreaterThan(features.loss_risk_index(67), 2.0);
            testCase.verifyEqual(features.kick_risk_index(67), 0.0, 'AbsTol', 1e-12, ...
                'Negative pit drop (losses) and negative gas z-score must not inflate kick_risk_index.');
        end

        function testDetectorsAreConfigDrivenExtractAllSegmentsEmitLevelAndRespectCorrectedPhysics(testCase)
            config = get_default_config();
            config.detectors.window = 15;
            config.detectors.min_event_points = 4;
            config.detectors.level1.warmup_points = 15;
            config.detectors.level2.warmup_points = 15;
            config.detectors.level3.warmup_points = 15;

            n = 140;
            [drilling_data, ecd, cuttings_load, packoff_index, mse, conn_mask] = ...
                createNominalDataset(n, config);

            % Two disjoint kicks (SPP DROPS, PitVolume rises, Gas rises, ECD < PP)
            % Kick #1: idx 25..31
            drilling_data.data.PitVolume(25:31) = 50 + (1:7)' * 1.2;
            drilling_data.data.Gas(25:31) = 1.0 + (1:7)' * 2.0;
            drilling_data.data.SPP(25:31) = 210 - (1:7)' * 8.0;
            ecd(25:31) = 1.02;

            % Kick #2: idx 65..71 (tests extraction of ALL segments without early break)
            drilling_data.data.PitVolume(65:71) = 50 + (1:7)' * 1.2;
            drilling_data.data.Gas(65:71) = 1.0 + (1:7)' * 2.0;
            drilling_data.data.SPP(65:71) = 210 - (1:7)' * 8.0;
            ecd(65:71) = 1.02;

            % Losses: idx 95..102 (PitVolume drops, SPP drops, FlowRate UNCHANGED, ECD > FG)
            drilling_data.data.PitVolume(95:102) = 50 - (1:8)' * 0.9;
            drilling_data.data.SPP(95:102) = 210 - (1:8)' * 5.0;
            drilling_data.data.FractureGradient(95:102) = 1.16;

            % Pack-off: idx 120..128 with NaN MSE on a connection at 116..117 inside local MSE window
            conn_mask(116:117) = true;
            mse(116:117) = NaN;
            packoff_index(120:128) = 1.20;
            cuttings_load(120:128) = 1.20 * config.thresholds.cuttings_capacity_m3;
            drilling_data.data.SPP(120:128) = 210 + (1:9)' * 10.0;
            drilling_data.data.Torque(120:128) = 12 + (1:9)' * 1.2;
            drilling_data.data.ROP(120:128) = linspace(11, 4, 9)';
            mse(120:128) = 2500;

            features = calculate_diagnostic_features(drilling_data, conn_mask, ...
                ecd, cuttings_load, packoff_index, mse, config);

            e1 = detect_events_level1(drilling_data, features, conn_mask, config);
            e2 = detect_events_level2(drilling_data, features, conn_mask, config);
            e3 = detect_events_level3(drilling_data, features, conn_mask, config);

            % Explicit numeric level columns
            testCase.verifyTrue(ismember('level', e1.Properties.VariableNames));
            testCase.verifyTrue(ismember('level', e2.Properties.VariableNames));
            testCase.verifyTrue(ismember('level', e3.Properties.VariableNames));
            testCase.verifyTrue(all(e1.level == 1));
            testCase.verifyTrue(all(e2.level == 2));
            testCase.verifyTrue(all(e3.level == 3));

            % All three detectors extract BOTH disjoint kicks (no break; after first)
            testCase.verifyEqual(sum(strcmp(e1.event_type, 'kick')), 2, ...
                'Level 1 must extract all disjoint kick segments.');
            testCase.verifyEqual(sum(strcmp(e2.event_type, 'kick')), 2, ...
                'Level 2 must extract all disjoint kick segments.');
            testCase.verifyEqual(sum(strcmp(e3.event_type, 'kick')), 2, ...
                'Level 3 must extract all disjoint kick segments.');

            % All three detectors catch losses with constant pump FlowRate
            testCase.verifyGreaterThanOrEqual(sum(strcmp(e1.event_type, 'losses')), 1);
            testCase.verifyGreaterThanOrEqual(sum(strcmp(e2.event_type, 'losses')), 1);
            testCase.verifyGreaterThanOrEqual(sum(strcmp(e3.event_type, 'losses')), 1);

            % All three detectors catch pack-off (including L3 with NaN MSE in window)
            testCase.verifyGreaterThanOrEqual(sum(strcmp(e1.event_type, 'packoff')), 1);
            testCase.verifyGreaterThanOrEqual(sum(strcmp(e2.event_type, 'packoff')), 1);
            testCase.verifyGreaterThanOrEqual(sum(strcmp(e3.event_type, 'packoff')), 1);

            % Verify L1 kick requires SPP drop (positive SPP rise must NOT trigger L1 kick)
            rise_data = drilling_data;
            rise_data.data.SPP(25:31) = 210 + (1:7)' * 8.0;
            rise_data.data.SPP(65:71) = 210 + (1:7)' * 8.0;
            rise_features = calculate_diagnostic_features(rise_data, conn_mask, ...
                ecd, cuttings_load, packoff_index, mse, config);
            e1_rise = detect_events_level1(rise_data, rise_features, conn_mask, config);
            testCase.verifyEqual(sum(strcmp(e1_rise.event_type, 'kick')), 0, ...
                'Level 1 kick detector must require SPP drop, not SPP rise.');

            % Verify detectors honor config thresholds
            strict_cfg = config;
            strict_cfg.detectors.level1.kick_pit_trend = 50.0;
            e1_strict = detect_events_level1(drilling_data, features, conn_mask, strict_cfg);
            testCase.verifyEqual(sum(strcmp(e1_strict.event_type, 'kick')), 0, ...
                'Level 1 must read kick_pit_trend threshold from config.');
        end

        function testAggregateDetectionsIsIsolatedFromGroundTruthMergesTransitivelyAndUsesObservableFeatures(testCase)
            config = get_default_config();
            t0 = datetime('2026-06-01 00:00:00');
            time = t0 + minutes((0:40)' * 15);

            % Build three transitively overlapping kick detections across Levels 1, 2, 3:
            %   L1: [idx 10, idx 14]
            %   L2: [idx 13, idx 18]  (overlaps L1)
            %   L3: [idx 17, idx 22]  (overlaps L2, does NOT directly overlap L1 -> tests transitivity)
            % Deliberately use English descriptions without Russian level labels to prove
            % aggregation reads numeric level column, not description text.
            e1 = makeDetectionTable(time(10), time(14), 2200, 'kick', 1, 0.80, 'custom text A');
            e2 = makeDetectionTable(time(13), time(18), 2210, 'kick', 2, 0.85, 'custom text B');
            e3 = makeDetectionTable(time(17), time(22), 2220, 'kick', 3, 0.75, 'custom text C');

            % Observable features (low intensity vs high intensity)
            low_feat = makeBaseFeatures(time);
            low_feat.ecd_vs_pp(10:22) = -0.04;
            low_feat.pit_volume_trend(10:22) = 1.5;
            low_feat.gas_zscore(10:22) = 2.0;

            high_feat = makeBaseFeatures(time);
            high_feat.ecd_vs_pp(10:22) = -0.35;
            high_feat.pit_volume_trend(10:22) = 12.0;
            high_feat.gas_zscore(10:22) = 12.0;

            % Passing a ground-truth table (like old complications) as 4th arg must fail
            fake_complications = table(time(10), time(22), 2200, {'kick'}, {'influx'}, 95, ...
                'VariableNames', {'start_time', 'end_time', 'start_md', 'type', 'mechanism', 'severity'});
            testCase.verifyError(@() aggregate_detections(e1, e2, e3, fake_complications), ...
                'aggregate_detections:GroundTruthForbidden');

            % Ground-truth-free aggregation with observable features
            res_low = aggregate_detections(e1, e2, e3, low_feat, config);
            res_high = aggregate_detections(e1, e2, e3, high_feat, config);

            % Transitive overlap merges all 3 detections into 1 Diagnostic Event spanning [10, 22]
            testCase.verifyEqual(height(res_low), 1);
            testCase.verifyEqual(res_low.start_time(1), time(10));
            testCase.verifyEqual(res_low.end_time(1), time(22));
            testCase.verifyEqual(res_low.event_type{1}, 'kick');

            % Observable severity in [0, 1] strictly reflects observable features
            testCase.verifyGreaterThanOrEqual(res_low.severity_score(1), 0.0);
            testCase.verifyLessThanOrEqual(res_high.severity_score(1), 1.0);
            testCase.verifyGreaterThan(res_high.severity_score(1), res_low.severity_score(1));

            % Exact weighted Risk Score check using config.risk.weights and numeric levels
            w = config.risk.weights;
            expected_high_risk = 100 * (w(1)*0.80 + w(2)*0.85 + w(3)*0.75 + w(4)*res_high.severity_score(1));
            testCase.verifyEqual(res_high.risk_score(1), expected_high_risk, 'AbsTol', 1e-9);
            testCase.verifyGreaterThan(res_high.risk_score(1), res_low.risk_score(1));

            % Config thresholds govern severity classification
            custom_cfg = config;
            custom_cfg.risk.thresholds = [10, 20, 30];
            res_custom = aggregate_detections(e1, e2, e3, low_feat, custom_cfg);
            testCase.verifyEqual(res_custom.severity{1}, 'critical');
        end

        function testPipelineRecomputesDiagnosticPhysicsFromPostResponseObservedData(testCase)
            config = get_default_config();
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = true;
            opts = struct('write_outputs', false, 'verbose', false);

            results = run_diagnostics_pipeline(config, opts);
            obs_data = results.drilling_data;
            n = height(obs_data.data);

            % Recompute physics strictly from post-response observed drilling_data
            [~, av_obs, ~, ~] = calculate_hydraulics(obs_data, zeros(n, 1), config);
            [cl_obs, ~, po_obs] = calculate_hole_cleaning(obs_data, av_obs, config);
            [ecd_obs, ~, ~, ~] = calculate_hydraulics(obs_data, cl_obs, config);
            [mse_obs, ~, ~] = calculate_mse(obs_data, config);

            testCase.verifyEqual(results.ECD, ecd_obs, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.cuttings_load, cl_obs, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.packoff_index, po_obs, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.MSE, mse_obs, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.features_data.ECD, ecd_obs, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.features_data.cuttings_load, cl_obs, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.features_data.packoff_index, po_obs, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.features_data.MSE, mse_obs, 'AbsTol', 1e-12);

            % During kick, post-response diluted MudWeight lowers diagnostic ECD below 1.15 g/cm^3
            kick_row = results.complications(find(strcmp(results.complications.type, 'kick'), 1, 'first'), :);
            k_mask = (obs_data.time >= kick_row.start_time) & (obs_data.time <= kick_row.end_time);
            testCase.verifyLessThan(min(results.ECD(k_mask)), 1.15, ...
                'Diagnostic ECD during kick must reflect post-response diluted MudWeight.');
        end

        function testControlScenarioProducesZeroFalsePositivesAndCleanEvaluation(testCase)
            opts = struct('write_outputs', false, 'verbose', false);
            seeds = [42, 7, 99];

            for k = 1:numel(seeds)
                cfg = get_default_config();
                cfg.simulation.random_seed = seeds(k);
                cfg.scenario.enable_perturbations = false;

                lastwarn('');
                res = run_diagnostics_pipeline(cfg, opts);
                [warn_msg, ~] = lastwarn;

                testCase.verifyEmpty(warn_msg, ...
                    sprintf('Unexpected warning in Control Scenario (seed %d): %s', seeds(k), warn_msg));
                testCase.verifyEqual(height(res.complications), 0);
                testCase.verifyEqual(height(res.events_L1), 0);
                testCase.verifyEqual(height(res.events_L2), 0);
                testCase.verifyEqual(height(res.events_L3), 0);
                testCase.verifyEqual(height(res.final_events), 0);

                testCase.verifyTrue(isfield(res, 'evaluation'));
                testCase.verifyEqual(res.evaluation.overall.TP, 0);
                testCase.verifyEqual(res.evaluation.overall.FP, 0, ...
                    sprintf('Control Scenario must have FP == 0 (seed %d).', seeds(k)));
                testCase.verifyEqual(res.evaluation.overall.FN, 0);
            end
        end

        function testPerturbedScenarioProducesReproducibleNonZeroMetricsAcrossAllCanonicalClasses(testCase)
            opts = struct('write_outputs', false, 'verbose', false);
            seeds = [42, 7, 99];
            canonical = {'kick', 'losses', 'packoff', 'stuck'};

            for k = 1:numel(seeds)
                cfg = get_default_config();
                cfg.simulation.random_seed = seeds(k);
                cfg.scenario.enable_perturbations = true;

                lastwarn('');
                res = run_diagnostics_pipeline(cfg, opts);
                [warn_msg, ~] = lastwarn;

                testCase.verifyEmpty(warn_msg, ...
                    sprintf('Unexpected warning in Perturbed Scenario (seed %d): %s', seeds(k), warn_msg));
                testCase.verifyTrue(isfield(res, 'evaluation'));
                testCase.verifyGreaterThanOrEqual(res.evaluation.overall.TP, 4);
                testCase.verifyGreaterThan(res.evaluation.overall.Precision, 0);
                testCase.verifyGreaterThan(res.evaluation.overall.Recall, 0);
                testCase.verifyGreaterThan(res.evaluation.overall.F1, 0);

                pt = res.evaluation.per_type;
                for c = 1:numel(canonical)
                    cls = canonical{c};
                    idx = find(strcmp(pt.event_type, cls), 1, 'first');
                    testCase.verifyNotEmpty(idx);
                    testCase.verifyGreaterThanOrEqual(pt.TP(idx), 1, ...
                        sprintf('Expected TP >= 1 for class "%s" (seed %d).', cls, seeds(k)));
                    testCase.verifyGreaterThan(pt.Precision(idx), 0, ...
                        sprintf('Expected Precision > 0 for class "%s" (seed %d).', cls, seeds(k)));
                    testCase.verifyGreaterThan(pt.Recall(idx), 0, ...
                        sprintf('Expected Recall > 0 for class "%s" (seed %d).', cls, seeds(k)));
                    testCase.verifyGreaterThan(pt.F1(idx), 0, ...
                        sprintf('Expected F1 > 0 for class "%s" (seed %d).', cls, seeds(k)));
                end
            end

            % Verify exact reproducibility on default seed 42
            cfg42 = get_default_config();
            cfg42.simulation.random_seed = 42;
            runA = run_diagnostics_pipeline(cfg42, opts);
            runB = run_diagnostics_pipeline(cfg42, opts);
            testCase.verifyEqual(runA.final_events, runB.final_events);
            testCase.verifyEqual(runA.evaluation, runB.evaluation);
        end
    end
end

function [drilling_data, ecd, cuttings_load, packoff_index, mse, conn_mask] = ...
    createNominalDataset(n, config)
    start_time = datetime('2026-06-01 00:00:00');
    time = start_time + minutes((0:n-1)' * config.simulation.dt_minutes);

    rng(101, 'twister');
    MD = linspace(2200, 2800, n)';
    TVD = MD * 0.95;
    ROP = 22.0 + 0.3 * sin((1:n)' / 3);
    WOB = 15.0 + 0.2 * cos((1:n)' / 4);
    RPM = 120.0 + 1.0 * sin((1:n)' / 5);
    Torque = 12.0 + 0.3 * sin((1:n)' / 2);
    Hookload = 60.0 + 0.8 * cos((1:n)' / 3);
    SPP = 210.0 + 1.5 * sin((1:n)' / 4);
    FlowRate = 1800.0 + 10.0 * cos((1:n)' / 5);
    MudWeight = repmat(1.18, n, 1);
    ECD = repmat(1.26, n, 1);
    PitVolume = 50.0 + 0.05 * sin((1:n)' / 2);
    Gas = 1.0 + 0.1 * sin((1:n)' / 3);
    PorePressure = repmat(1.10, n, 1);
    FractureGradient = repmat(1.70, n, 1);

    drilling_data = struct();
    drilling_data.time = time;
    drilling_data.data = table(MD, TVD, ROP, WOB, RPM, Torque, Hookload, ...
        SPP, FlowRate, MudWeight, ECD, PitVolume, Gas, PorePressure, FractureGradient);

    ecd = ECD;
    cuttings_load = zeros(n, 1);
    packoff_index = zeros(n, 1);
    mse = repmat(750.0, n, 1);
    conn_mask = false(n, 1);
end

function tbl = makeDetectionTable(start_t, end_t, start_md, event_type, level, conf, desc)
    tbl = table(start_t, end_t, start_md, {event_type}, level, conf, {desc}, ...
        'VariableNames', {'start_time', 'end_time', 'start_md', ...
                          'event_type', 'level', 'confidence', 'description'});
end

function feat = makeBaseFeatures(time)
    n = numel(time);
    feat = struct();
    feat.time = time;
    feat.is_drilling = true(n, 1);
    feat.ecd_vs_pp = repmat(0.12, n, 1);
    feat.fg_vs_ecd = repmat(0.45, n, 1);
    feat.pit_volume_trend = zeros(n, 1);
    feat.gas_zscore = zeros(n, 1);
    feat.spp_deviation = zeros(n, 1);
    feat.torque_zscore = zeros(n, 1);
    feat.hookload_zscore = zeros(n, 1);
    feat.hookload_deviation = zeros(n, 1);
    feat.packoff_index = zeros(n, 1);
    feat.stuck_risk_index = zeros(n, 1);
end
