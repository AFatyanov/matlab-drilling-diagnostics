classdef QuietModeAndDeadCodeTest < matlab.unittest.TestCase
% QUIETMODEANDDEADCODETEST Tests verifying true quiet mode (opts.verbose = false),
% readable English verbose mode (opts.verbose = true), and removal of unused
% configuration keys and dead fields without behavioral regressions.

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
        function testQuietModeProducesEmptyConsoleOutputForPerturbedAndControlScenarios(testCase)
            testCase.addTeardown(@() close('all'));

            scenarios = [true, false];
            plot_modes = [false, true];

            for s = 1:numel(scenarios)
                config = get_default_config();
                config.simulation.random_seed = 42;
                config.scenario.enable_perturbations = scenarios(s);

                for p = 1:numel(plot_modes)
                    opts = struct( ...
                        'write_outputs', false, ...
                        'generate_plots', plot_modes(p), ...
                        'verbose', false);

                    [console_log, results] = evalc('run_diagnostics_pipeline(config, opts)');

                    testCase.verifyEmpty(console_log, sprintf( ...
                        ['Expected completely empty console output when verbose=false ' ...
                         '(enable_perturbations=%d, generate_plots=%d), got: %s'], ...
                        scenarios(s), plot_modes(p), console_log));
                    testCase.verifyTrue(isstruct(results));
                    testCase.verifyFalse(isfield(results.config, 'runtime'), ...
                        'Pipeline must not leak internal runtime verbosity flag into results.config.');
                end
            end
        end

        function testVerboseModeProducesNonEmptyEnglishLogsAndPreservesDirectModuleDefaults(testCase)
            testCase.addTeardown(@() close('all'));

            config = get_default_config();
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = true;
            opts = struct( ...
                'write_outputs', false, ...
                'generate_plots', true, ...
                'verbose', true);

            [console_log, results] = evalc('run_diagnostics_pipeline(config, opts)');

            testCase.verifyNotEmpty(console_log, ...
                'Verbose pipeline run must produce readable progress logs.');
            testCase.verifyEmpty(regexp(console_log, '[\x{0400}-\x{04FF}]', 'once'), ...
                'Verbose pipeline logs must contain zero Cyrillic characters.');
            testCase.verifyTrue(contains(console_log, 'DRILLING COMPLICATIONS DIAGNOSTICS PIPELINE'));
            testCase.verifyTrue(contains(console_log, '[1/13]'));
            testCase.verifyTrue(contains(console_log, '[12/13]'));
            testCase.verifyTrue(contains(console_log, '[13/13]'));
            testCase.verifyTrue(contains(console_log, 'Formation model initialized:'));
            testCase.verifyTrue(contains(console_log, 'Diagnostic plots generated successfully'));
            testCase.verifyTrue(contains(console_log, 'Summary report generated:'));

            % Direct single-module calls without explicit quiet flag remain verbose by default
            [fm_log, ~] = evalc('generate_formation_model()');
            testCase.verifyNotEmpty(fm_log);
            testCase.verifyTrue(contains(fm_log, 'Formation model initialized:'));

            [rep_log, ~] = evalc([ ...
                'generate_report(results.drilling_data, results.final_events, ' ...
                'results.conn_table, results.complications, results.evaluation)']);
            testCase.verifyNotEmpty(rep_log);
            testCase.verifyTrue(contains(rep_log, 'Summary report generated:'));
        end

        function testUnusedConfigKeysAndDeadFieldsRemovedWithUnchangedDefaultMetrics(testCase)
            config = get_default_config();

            % Removed unused configuration keys must be absent
            testCase.verifyFalse(isfield(config.fluid, 'pv'), ...
                'Unused config.fluid.pv must be removed.');
            testCase.verifyFalse(isfield(config.fluid, 'yp'), ...
                'Unused config.fluid.yp must be removed.');
            testCase.verifyFalse(isfield(config.refs, 'HSI'), ...
                'Unused config.refs.HSI must be removed.');
            testCase.verifyFalse(isfield(config.thresholds, 'stuck_index'), ...
                'Unused config.thresholds.stuck_index must be removed.');

            % Active detector stuck_index thresholds must remain intact
            testCase.verifyTrue(isfield(config.detectors.level2, 'stuck_index'));
            testCase.verifyTrue(isfield(config.detectors.level3, 'stuck_index'));

            % Dead complications_ground_truth field must be absent from drilling_data
            quiet_cfg = config;
            quiet_cfg.runtime.verbose = false;
            drilling_data = generate_synthetic_drilling(quiet_cfg);
            testCase.verifyFalse(isfield(drilling_data, 'complications_ground_truth'), ...
                'Unused drilling_data.complications_ground_truth field must be removed.');

            % Default seed=42 Perturbed Scenario metrics must remain unchanged
            opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', false);
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = true;
            results = run_diagnostics_pipeline(config, opts);

            testCase.verifyFalse(isfield(results.drilling_data, 'complications_ground_truth'));
            testCase.verifyEqual(results.evaluation.overall.TP, 4);
            testCase.verifyEqual(results.evaluation.overall.FP, 0);
            testCase.verifyEqual(results.evaluation.overall.FN, 0);
            testCase.verifyEqual(results.evaluation.overall.Precision, 1.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.evaluation.overall.Recall, 1.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(results.evaluation.overall.F1, 1.0, 'AbsTol', 1e-12);

            % Control Scenario remains zero complications / zero false positives
            ctrl_cfg = config;
            ctrl_cfg.scenario.enable_perturbations = false;
            ctrl_res = run_diagnostics_pipeline(ctrl_cfg, opts);
            testCase.verifyEqual(height(ctrl_res.complications), 0);
            testCase.verifyEqual(height(ctrl_res.final_events), 0);
        end
    end
end
