classdef BenchmarkSuiteTest < matlab.unittest.TestCase
% BENCHMARKSUITETEST Tests at the run_benchmark_suite seam verifying
% determinism, summary schema and aggregation invariants, Control Scenario
% false-positive suppression, quiet execution, and input validation.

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
        function testCompactSubsetDeterminismSchemaInvariantsAndQuietExecution(testCase)
            output_dir = fullfile(testCase.RepoRoot, 'output');
            output_existed_before = isfolder(output_dir);

            seeds = [1, 7, 42];
            [console_log, summary1] = evalc('run_benchmark_suite(seeds)');
            summary2 = run_benchmark_suite(seeds);

            % Quiet execution and no filesystem side effects
            testCase.verifyEmpty(console_log, ...
                sprintf('run_benchmark_suite must produce zero console output, got: %s', console_log));
            if ~output_existed_before
                testCase.verifyFalse(isfolder(output_dir), ...
                    'run_benchmark_suite must not create repository output/ directory.');
            end

            % Strict determinism across repeated runs
            testCase.verifyEqual(summary1, summary2, ...
                'Repeated run_benchmark_suite calls with identical seeds must return identical summaries.');

            % Top-level metadata
            testCase.verifyEqual(summary1.seeds, seeds(:));
            testCase.verifyEqual(summary1.n_seeds, numel(seeds));

            % Perturbed per-seed schema and row-level invariants
            ps = summary1.perturbed.per_seed;
            testCase.verifyTrue(istable(ps));
            testCase.verifyEqual(height(ps), numel(seeds));
            testCase.verifyEqual(ps.Properties.VariableNames, ...
                {'seed', 'complications', 'events', 'TP', 'FP', 'FN', 'Precision', 'Recall', 'F1'});
            testCase.verifyEqual(ps.seed, seeds(:));
            testCase.verifyEqual(ps.TP + ps.FN, ps.complications);
            testCase.verifyEqual(ps.TP + ps.FP, ps.events);
            verifyUnitIntervalMetrics(testCase, ps.Precision, ps.Recall, ps.F1);

            % Perturbed per-type schema and canonical classes
            pt = summary1.perturbed.per_type;
            testCase.verifyTrue(istable(pt));
            testCase.verifyEqual(pt.Properties.VariableNames, ...
                {'event_type', 'TP', 'FP', 'FN', 'Precision', 'Recall', 'F1'});
            testCase.verifyEqual(pt.event_type, {'kick'; 'losses'; 'packoff'; 'stuck'});
            verifyUnitIntervalMetrics(testCase, pt.Precision, pt.Recall, pt.F1);

            % Perturbed overall schema and aggregation invariants
            ov = summary1.perturbed.overall;
            testCase.verifyTrue(isstruct(ov));
            testCase.verifyEqual(sum(pt.TP), ov.TP);
            testCase.verifyEqual(sum(pt.FP), ov.FP);
            testCase.verifyEqual(sum(pt.FN), ov.FN);
            testCase.verifyEqual(sum(ps.TP), ov.TP);
            testCase.verifyEqual(sum(ps.FP), ov.FP);
            testCase.verifyEqual(sum(ps.FN), ov.FN);
            testCase.verifyGreaterThan(ov.TP, 0);
            verifyUnitIntervalMetrics(testCase, ov.Precision, ov.Recall, ov.F1);

            % Verify seed 42 reference row matches single-run expectation (TP=4, FP=0, FN=0)
            row42 = ps(ps.seed == 42, :);
            testCase.verifyEqual(row42.complications, 4);
            testCase.verifyEqual(row42.events, 4);
            testCase.verifyEqual(row42.TP, 4);
            testCase.verifyEqual(row42.FP, 0);
            testCase.verifyEqual(row42.FN, 0);

            % Control Scenario schema and zero-FP invariants
            ctrl = summary1.control;
            testCase.verifyTrue(isstruct(ctrl));
            testCase.verifyTrue(istable(ctrl.per_seed));
            testCase.verifyEqual(height(ctrl.per_seed), numel(seeds));
            testCase.verifyEqual(ctrl.per_seed.Properties.VariableNames, ...
                {'seed', 'complications', 'events', 'FP'});
            testCase.verifyEqual(ctrl.per_seed.seed, seeds(:));
            testCase.verifyEqual(ctrl.total_complications, 0);
            testCase.verifyEqual(ctrl.total_fp, 0);
            testCase.verifyEqual(sum(ctrl.per_seed.complications), 0);
            testCase.verifyEqual(sum(ctrl.per_seed.events), 0);
            testCase.verifyEqual(sum(ctrl.per_seed.FP), 0);
        end

        function testBaseConfigHonoredAndInvalidSeedsRejected(testCase)
            % Even if base_config starts with enable_perturbations=false,
            % run_benchmark_suite still sweeps both Perturbed and Control Scenarios,
            % while honoring scenario zone overrides.
            cfg = get_default_config();
            cfg.scenario.enable_perturbations = false;
            cfg.scenario.overpressure_zone.enabled = false;

            summary = run_benchmark_suite(42, cfg);
            testCase.verifyEqual(summary.n_seeds, 1);
            testCase.verifyEqual(summary.perturbed.overall.TP, 3);
            testCase.verifyEqual(summary.perturbed.overall.FP, 0);
            testCase.verifyEqual(summary.perturbed.overall.FN, 0);
            kick_row = summary.perturbed.per_type(strcmp(summary.perturbed.per_type.event_type, 'kick'), :);
            testCase.verifyEqual(kick_row.TP, 0);
            testCase.verifyEqual(kick_row.FN, 0);
            testCase.verifyEqual(summary.control.total_complications, 0);
            testCase.verifyEqual(summary.control.total_fp, 0);

            % Invalid seed arguments must fail loudly
            testCase.verifyError(@() run_benchmark_suite('invalid'), ...
                'run_benchmark_suite:InvalidSeeds');
            testCase.verifyError(@() run_benchmark_suite([1, NaN]), ...
                'run_benchmark_suite:InvalidSeeds');
            testCase.verifyError(@() run_benchmark_suite([1, Inf]), ...
                'run_benchmark_suite:InvalidSeeds');
            testCase.verifyError(@() run_benchmark_suite([1, 2; 3, 4]), ...
                'run_benchmark_suite:InvalidSeeds');
        end
    end
end

function verifyUnitIntervalMetrics(testCase, precision, recall, f1)
    vals = [precision(:); recall(:); f1(:)];
    testCase.verifyTrue(all(isfinite(vals)), 'All evaluation metrics must be finite.');
    testCase.verifyGreaterThanOrEqual(min(vals), 0.0);
    testCase.verifyLessThanOrEqual(max(vals), 1.0);
end
