classdef ControlScenarioTest < matlab.unittest.TestCase
% CONTROLSCENARIOTEST Baseline generator invariants and Control Scenario pipeline tests.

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
        function testInitialHookloadUsesValidInitialMudWeightBuoyancy(testCase)
            config = get_default_config();
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = false;

            drilling_data = generate_synthetic_drilling(config);
            data = drilling_data.data;

            testCase.verifyGreaterThan(data.MudWeight(1), 1.0);

            string_weight_1 = config.physics.base_bha_weight + ...
                data.MD(1) * config.physics.pipe_weight_per_m;
            expected_buoyancy_1 = 1 - data.MudWeight(1) / config.physics.steel_density_equiv;
            expected_buoyant_weight_1 = string_weight_1 * expected_buoyancy_1;

            % At i=1 (t=0, Connection), Hookload = string_weight * buoyancy * (1 + rand()*0.05)
            testCase.verifyGreaterThanOrEqual(data.Hookload(1), expected_buoyant_weight_1 - 1e-6);
            testCase.verifyLessThanOrEqual(data.Hookload(1), expected_buoyant_weight_1 * 1.05 + 1e-6);
            testCase.verifyLessThan(data.Hookload(1), string_weight_1 * 0.95);
        end

        function testPitVolumeBaselineNoiseIsStationaryMeanReverting(testCase)
            seeds = [42, 7, 123];

            for k = 1:numel(seeds)
                config = get_default_config();
                config.simulation.n_points = 4000;
                config.simulation.random_seed = seeds(k);
                config.scenario.enable_perturbations = false;

                drilling_data = generate_synthetic_drilling(config);
                pit_volume = drilling_data.data.PitVolume;

                % Stationary AR(1) around 50 m^3 must not drift away over 4000 points
                testCase.verifyEqual(mean(pit_volume), 50.0, 'AbsTol', 0.25);
                testCase.verifyLessThan(max(abs(pit_volume - 50.0)), 1.5);
            end
        end

        function testControlScenarioRunsWithZeroComplicationsAndCoherentPhysics(testCase)
            default_cfg = get_default_config();
            testCase.verifyTrue(isfield(default_cfg, 'scenario'));
            testCase.verifyTrue(isfield(default_cfg.scenario, 'enable_perturbations'));
            testCase.verifyTrue(default_cfg.scenario.enable_perturbations);

            seeds = [42, 99];
            opts = struct('write_outputs', false, 'verbose', false);

            for k = 1:numel(seeds)
                config = get_default_config();
                config.simulation.random_seed = seeds(k);
                config.scenario.enable_perturbations = false;

                results = run_diagnostics_pipeline(config, opts);
                data = results.drilling_data.data;

                % Control Scenario must trigger zero Complication records
                testCase.verifyEqual(height(results.complications), 0);

                % Both drilling and Connection intervals must be represented
                testCase.verifyGreaterThan(sum(results.conn_mask), 0);
                testCase.verifyGreaterThan(sum(~results.conn_mask), 0);

                % Cuttings load must remain bounded below critical threshold
                testCase.verifyLessThan(max(results.packoff_index), 1.0);
                testCase.verifyLessThan(max(results.cuttings_load), config.thresholds.cuttings_capacity_m3);

                % ECD must remain within the mud window (PP < ECD < FG) and realistic during drilling
                testCase.verifyTrue(all(results.ECD > data.PorePressure));
                testCase.verifyTrue(all(results.ECD < data.FractureGradient));
                mean_drilling_ecd = mean(results.ECD(~results.conn_mask));
                testCase.verifyGreaterThanOrEqual(mean_drilling_ecd, 1.22);
                testCase.verifyLessThanOrEqual(mean_drilling_ecd, 1.30);

                % MSE must be NaN on Connection intervals and positive finite while drilling
                testCase.verifyTrue(all(isnan(results.MSE(results.conn_mask))));
                drilling_mse = results.MSE(~results.conn_mask);
                testCase.verifyTrue(all(isfinite(drilling_mse) & drilling_mse > 0));
            end
        end
    end
end
