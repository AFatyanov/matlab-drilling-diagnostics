classdef PipelineSmokeTest < matlab.unittest.TestCase
% PIPELINESMOKETEST Smoke and determinism tests for run_diagnostics_pipeline.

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
        function testPipelineRunsInMemoryWithoutMutatingRepo(testCase)
            output_dir = fullfile(testCase.RepoRoot, 'output');
            output_existed_before = isfolder(output_dir);

            config = get_default_config();
            opts = struct('write_outputs', false, 'verbose', false);

            results = run_diagnostics_pipeline(config, opts);

            n_points = config.simulation.n_points;
            testCase.verifyTrue(isstruct(results));
            testCase.verifyTrue(isfield(results, 'drilling_data'));
            testCase.verifyEqual(height(results.drilling_data.data), n_points);
            testCase.verifyEqual(numel(results.conn_mask), n_points);
            testCase.verifyEqual(numel(results.ECD), n_points);
            testCase.verifyEqual(numel(results.cuttings_load), n_points);
            testCase.verifyEqual(numel(results.packoff_index), n_points);
            testCase.verifyEqual(numel(results.MSE), n_points);
            testCase.verifyTrue(istable(results.complications));
            testCase.verifyTrue(isstruct(results.features_data));
            testCase.verifyTrue(istable(results.events_L1));
            testCase.verifyTrue(istable(results.events_L2));
            testCase.verifyTrue(istable(results.events_L3));
            testCase.verifyTrue(istable(results.final_events));
            testCase.verifyNotEmpty(results.report_text);

            if ~output_existed_before
                testCase.verifyFalse(isfolder(output_dir), ...
                    'In-memory pipeline run must not create repository output/ directory.');
            end
        end

        function testPipelineIsDeterministicForSameSeed(testCase)
            config = get_default_config();
            config.simulation.random_seed = 42;
            opts = struct('write_outputs', false, 'verbose', false);

            run1 = run_diagnostics_pipeline(config, opts);
            run2 = run_diagnostics_pipeline(config, opts);

            testCase.verifyEqual(run1.drilling_data.data, run2.drilling_data.data);
            testCase.verifyEqual(run1.conn_mask, run2.conn_mask);
            testCase.verifyEqual(run1.ECD, run2.ECD);
            testCase.verifyEqual(run1.cuttings_load, run2.cuttings_load);
            testCase.verifyEqual(run1.packoff_index, run2.packoff_index);
            testCase.verifyEqual(run1.MSE, run2.MSE);
            testCase.verifyEqual(run1.complications, run2.complications);
            testCase.verifyEqual(run1.features_data, run2.features_data);
            testCase.verifyEqual(run1.events_L1, run2.events_L1);
            testCase.verifyEqual(run1.events_L2, run2.events_L2);
            testCase.verifyEqual(run1.events_L3, run2.events_L3);
            testCase.verifyEqual(run1.final_events, run2.final_events);
        end

        function testDifferentSeedsProduceDifferentSimulationData(testCase)
            opts = struct('write_outputs', false, 'verbose', false);

            config1 = get_default_config();
            config1.simulation.random_seed = 42;
            run1 = run_diagnostics_pipeline(config1, opts);

            config2 = get_default_config();
            config2.simulation.random_seed = 99;
            run2 = run_diagnostics_pipeline(config2, opts);

            testCase.verifyNotEqual(run1.drilling_data.data.WOB, run2.drilling_data.data.WOB);
            testCase.verifyNotEqual(run1.drilling_data.data.PitVolume, run2.drilling_data.data.PitVolume);
        end

        function testPipelineWritesAllOutputsToCustomDirectory(testCase)
            import matlab.unittest.fixtures.TemporaryFolderFixture

            output_dir_repo = fullfile(testCase.RepoRoot, 'output');
            repo_output_existed_before = isfolder(output_dir_repo);

            fixture = testCase.applyFixture(TemporaryFolderFixture);
            custom_dir = fullfile(fixture.Folder, 'custom_output');

            testCase.addTeardown(@() close('all'));

            config = get_default_config();
            opts = struct( ...
                'write_outputs', true, ...
                'output_dir', custom_dir, ...
                'generate_plots', true, ...
                'verbose', false);

            results = run_diagnostics_pipeline(config, opts);

            testCase.verifyEqual(results.output_dir, custom_dir);

            expected_files = { ...
                'raw_drilling_data.csv', ...
                'diagnostic_features.csv', ...
                'detected_events.csv', ...
                'drilling_diagnostics_results.mat', ...
                'diagnostic_summary.txt', ...
                'diagnostic_timeseries.png', ...
                'risk_timeline.png', ...
                'events_for_web.json'};

            for i = 1:numel(expected_files)
                file_path = fullfile(custom_dir, expected_files{i});
                file_exists = isfile(file_path);
                testCase.verifyTrue(file_exists, ...
                    sprintf('Expected output file missing: %s', expected_files{i}));
                if file_exists
                    info = dir(file_path);
                    testCase.verifyGreaterThan(info.bytes, 0, ...
                        sprintf('Expected output file to be non-empty: %s', expected_files{i}));
                end
            end

            json_payload = jsondecode(fileread(fullfile(custom_dir, 'events_for_web.json')));
            testCase.verifyEqual(json_payload.total_events, height(results.final_events));

            if ~repo_output_existed_before
                testCase.verifyFalse(isfolder(output_dir_repo), ...
                    'Custom output_dir run must not create repository output/ directory.');
            end
        end
    end
end
