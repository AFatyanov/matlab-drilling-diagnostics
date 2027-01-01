classdef OutputsAndLocalizationTest < matlab.unittest.TestCase
% OUTPUTSANDLOCALIZATIONTEST Integration tests at the pipeline/output seam for
% English localization, report evaluation metrics, publication-ready plots, and
% eight-artifact export integrity.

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
        function testPipelineOutputsAndConsoleLogsContainZeroCyrillic(testCase)
            config = get_default_config();
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = true;
            opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', true);

            [console_log, results] = evalc('run_diagnostics_pipeline(config, opts)'); %#ok<ASGLU>

            testCase.verifyEmpty(regexp(console_log, '[\x{0400}-\x{04FF}]', 'once'), ...
                'Verbose pipeline console output must contain zero Cyrillic characters.');
            testCase.verifyEmpty(regexp(results.report_text, '[\x{0400}-\x{04FF}]', 'once'), ...
                'Generated summary report must contain zero Cyrillic characters.');

            for i = 1:height(results.final_events)
                testCase.verifyEmpty(regexp(results.final_events.explanation{i}, '[\x{0400}-\x{04FF}]', 'once'), ...
                    sprintf('Diagnostic Event %d explanation contains Cyrillic characters.', i));
            end

            level_tables = {results.events_L1, results.events_L2, results.events_L3};
            for lvl = 1:numel(level_tables)
                tbl = level_tables{lvl};
                for i = 1:height(tbl)
                    testCase.verifyEmpty(regexp(tbl.description{i}, '[\x{0400}-\x{04FF}]', 'once'), ...
                        sprintf('Level %d Detection %d description contains Cyrillic characters.', lvl, i));
                end
            end
        end

        function testReportIncludesScenarioSummaryAndEvaluationMetricTable(testCase)
            config = get_default_config();
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = true;
            opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', false);

            results = run_diagnostics_pipeline(config, opts);
            report_text = results.report_text;

            testCase.verifyEmpty(regexp(report_text, '[\x{0400}-\x{04FF}]', 'once'));
            testCase.verifyTrue(contains(report_text, 'Perturbed Scenario'), ...
                'Report must identify Perturbed Scenario mode.');
            testCase.verifyTrue(contains(report_text, 'Evaluation Metric'), ...
                'Report must include an Evaluation Metric section.');
            testCase.verifyTrue(contains(report_text, 'Precision') && ...
                                contains(report_text, 'Recall') && ...
                                contains(report_text, 'F1'), ...
                'Report must display TP/FP/FN/Precision/Recall/F1 metrics.');
            testCase.verifyTrue(contains(report_text, 'Risk Score'), ...
                'Report must include Risk Score for detected Diagnostic Events.');

            % Direct call with optional 5th argument must match pipeline report structure
            direct_report = generate_report(results.drilling_data, results.final_events, ...
                results.conn_table, results.complications, results.evaluation);
            testCase.verifyEmpty(regexp(direct_report, '[\x{0400}-\x{04FF}]', 'once'));
            testCase.verifyTrue(contains(direct_report, 'Evaluation Metric'));

            % Backward-compatible 4-argument call must still succeed without error
            report_4arg = generate_report(results.drilling_data, results.final_events, ...
                results.conn_table, results.complications);
            testCase.verifyEmpty(regexp(report_4arg, '[\x{0400}-\x{04FF}]', 'once'));

            % Control Scenario report must identify Control Scenario and zero Diagnostic Events
            ctrl_cfg = config;
            ctrl_cfg.scenario.enable_perturbations = false;
            ctrl_res = run_diagnostics_pipeline(ctrl_cfg, opts);
            testCase.verifyEmpty(regexp(ctrl_res.report_text, '[\x{0400}-\x{04FF}]', 'once'));
            testCase.verifyTrue(contains(ctrl_res.report_text, 'Control Scenario'), ...
                'Report must identify Control Scenario mode when perturbations are disabled.');
            testCase.verifyTrue(contains(ctrl_res.report_text, 'Evaluation Metric'));
        end

        function testPlotDiagnosticsShadesConnectionsHasCleanLegendsAndEnglishLabels(testCase)
            testCase.addTeardown(@() close('all'));

            % Perturbed Scenario with Connections and Diagnostic Events
            config = get_default_config();
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = true;
            opts = struct('write_outputs', false, 'generate_plots', false, 'verbose', false);
            results = run_diagnostics_pipeline(config, opts);

            lastwarn('');
            [plot_log, figs] = evalc([ ...
                'plot_diagnostics(results.drilling_data, results.features_data, ' ...
                'results.final_events, results.conn_mask, results.ECD, ' ...
                'results.cuttings_load, results.packoff_index, results.MSE)']);
            [warn_msg, warn_id] = lastwarn;

            testCase.verifyTrue(isempty(warn_msg) || isHeadlessGraphicsWarning(warn_msg, warn_id), ...
                sprintf('Unexpected warning in plot_diagnostics: %s', warn_msg));
            testCase.verifyEmpty(regexp(plot_log, '[\x{0400}-\x{04FF}]', 'once'), ...
                'plot_diagnostics console output must contain zero Cyrillic characters.');
            testCase.verifyTrue(isgraphics(figs.timeseries));
            testCase.verifyTrue(isgraphics(figs.risk_timeline));

            % Verify zero Cyrillic characters across all titles, labels, legends, and text objects
            assertFigureHasNoCyrillic(testCase, figs.timeseries, 'diagnostic_timeseries');
            assertFigureHasNoCyrillic(testCase, figs.risk_timeline, 'risk_timeline');

            % Every time-series subplot must shade all Connection intervals cleanly
            ts_axes = findall(figs.timeseries, 'Type', 'axes');
            testCase.verifyEqual(numel(ts_axes), 6, ...
                'diagnostic_timeseries figure must contain 6 subplots.');

            n_conn = height(results.conn_table);
            n_evt = height(results.final_events);
            for k = 1:numel(ts_axes)
                ax = ts_axes(k);
                patches = findall(ax, 'Type', 'patch');
                testCase.verifyGreaterThanOrEqual(numel(patches), n_conn, ...
                    sprintf('Subplot %d must shade all %d Connection intervals.', k, n_conn));

                % Duplicate shading patches must not leak into legends
                visible_patches = findall(ax, 'Type', 'patch', 'HandleVisibility', 'on');
                testCase.verifyLessThanOrEqual(numel(visible_patches), 2, ...
                    sprintf('Subplot %d has too many legend-visible patches (%d).', k, numel(visible_patches)));
            end

            % Verify ZERO auto-generated data1..dataN legend entries on both figures
            all_legends = [findall(figs.timeseries, 'Type', 'legend'); ...
                           findall(figs.risk_timeline, 'Type', 'legend')];
            testCase.verifyNotEmpty(all_legends, ...
                'Expected at least one legend on diagnostic figures.');

            has_connection_legend = false;
            has_event_legend = false;
            for k = 1:numel(all_legends)
                entries = cellstr(all_legends(k).String);
                for j = 1:numel(entries)
                    entry = strtrim(entries{j});
                    testCase.verifyEmpty(regexp(entry, '^data\d+$', 'once'), ...
                        sprintf('Auto-generated legend entry "%s" must not appear.', entry));
                    if strcmp(entry, 'Connection')
                        has_connection_legend = true;
                    end
                    if strcmp(entry, 'Diagnostic Event')
                        has_event_legend = true;
                    end
                end
            end
            testCase.verifyTrue(has_connection_legend, ...
                'Legend should identify shaded Connection intervals.');
            if n_evt > 0
                testCase.verifyTrue(has_event_legend, ...
                    'Legend should identify highlighted Diagnostic Event intervals.');
            end

            % Control Scenario (zero Diagnostic Events) must render cleanly in English
            ctrl_cfg = config;
            ctrl_cfg.scenario.enable_perturbations = false;
            ctrl_res = run_diagnostics_pipeline(ctrl_cfg, opts);

            lastwarn('');
            ctrl_figs = plot_diagnostics(ctrl_res.drilling_data, ctrl_res.features_data, ...
                ctrl_res.final_events, ctrl_res.conn_mask, ctrl_res.ECD, ...
                ctrl_res.cuttings_load, ctrl_res.packoff_index, ctrl_res.MSE);
            [ctrl_warn, ctrl_warn_id] = lastwarn;

            testCase.verifyTrue(isempty(ctrl_warn) || isHeadlessGraphicsWarning(ctrl_warn, ctrl_warn_id), ...
                sprintf('Unexpected warning in Control Scenario plot_diagnostics: %s', ctrl_warn));
            assertFigureHasNoCyrillic(testCase, ctrl_figs.timeseries, 'control_timeseries');
            assertFigureHasNoCyrillic(testCase, ctrl_figs.risk_timeline, 'control_risk_timeline');
        end

        function testFullEightArtifactExportProducesValidEnglishArtifacts(testCase)
            import matlab.unittest.fixtures.TemporaryFolderFixture

            repo_output_dir = fullfile(testCase.RepoRoot, 'output');
            repo_output_existed = isfolder(repo_output_dir);

            fixture = testCase.applyFixture(TemporaryFolderFixture);
            export_dir = fullfile(fixture.Folder, 'artifacts_export');
            testCase.addTeardown(@() close('all'));

            config = get_default_config();
            config.simulation.random_seed = 42;
            config.scenario.enable_perturbations = true;
            opts = struct( ...
                'write_outputs', true, ...
                'output_dir', export_dir, ...
                'generate_plots', true, ...
                'verbose', false);

            lastwarn('');
            results = run_diagnostics_pipeline(config, opts);
            [warn_msg, warn_id] = lastwarn;
            testCase.verifyTrue(isempty(warn_msg) || isHeadlessGraphicsWarning(warn_msg, warn_id), ...
                sprintf('Unexpected warning during full 8-artifact export: %s', warn_msg));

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
                fpath = fullfile(export_dir, expected_files{i});
                testCase.verifyTrue(isfile(fpath), ...
                    sprintf('Missing exported artifact: %s', expected_files{i}));
                info = dir(fpath);
                testCase.verifyGreaterThan(info.bytes, 0, ...
                    sprintf('Exported artifact is empty: %s', expected_files{i}));
            end

            % Validate CSV artifacts are readable and dimensionally accurate
            raw_tbl = readtable(fullfile(export_dir, 'raw_drilling_data.csv'));
            testCase.verifyEqual(height(raw_tbl), config.simulation.n_points);

            feat_tbl = readtable(fullfile(export_dir, 'diagnostic_features.csv'));
            testCase.verifyEqual(height(feat_tbl), config.simulation.n_points);

            evt_tbl = readtable(fullfile(export_dir, 'detected_events.csv'));
            testCase.verifyEqual(height(evt_tbl), height(results.final_events));
            evt_csv_text = fileread(fullfile(export_dir, 'detected_events.csv'));
            testCase.verifyEmpty(regexp(evt_csv_text, '[\x{0400}-\x{04FF}]', 'once'));

            % Validate MAT archive loads cleanly with evaluation metrics
            mat_data = load(fullfile(export_dir, 'drilling_diagnostics_results.mat'), 'results');
            testCase.verifyTrue(isfield(mat_data, 'results'));
            testCase.verifyTrue(isfield(mat_data.results, 'evaluation'));
            testCase.verifyEqual(mat_data.results.evaluation.overall.TP, results.evaluation.overall.TP);

            % Validate UTF-8 summary report has English Evaluation Metrics and zero Cyrillic
            summary_txt = fileread(fullfile(export_dir, 'diagnostic_summary.txt'));
            testCase.verifyEmpty(regexp(summary_txt, '[\x{0400}-\x{04FF}]', 'once'));
            testCase.verifyTrue(contains(summary_txt, 'Evaluation Metric'));
            testCase.verifyTrue(contains(summary_txt, 'OVERALL'));

            % Validate both PNG figures are valid non-empty RGB images
            img_ts = imread(fullfile(export_dir, 'diagnostic_timeseries.png'));
            testCase.verifyEqual(ndims(img_ts), 3);
            testCase.verifyGreaterThan(size(img_ts, 1), 400);
            testCase.verifyGreaterThan(size(img_ts, 2), 600);

            img_risk = imread(fullfile(export_dir, 'risk_timeline.png'));
            testCase.verifyEqual(ndims(img_risk), 3);
            testCase.verifyGreaterThan(size(img_risk, 1), 300);
            testCase.verifyGreaterThan(size(img_risk, 2), 600);

            % Validate JSON export parses cleanly and contains zero Cyrillic
            json_raw = fileread(fullfile(export_dir, 'events_for_web.json'));
            testCase.verifyEmpty(regexp(json_raw, '[\x{0400}-\x{04FF}]', 'once'));
            json_obj = jsondecode(json_raw);
            testCase.verifyEqual(json_obj.total_events, height(results.final_events));

            if ~repo_output_existed
                testCase.verifyFalse(isfolder(repo_output_dir), ...
                    'Export to temporary folder must not create repository output/ directory.');
            end
        end
    end
end

function assertFigureHasNoCyrillic(testCase, fig, label)
    axes_list = findall(fig, 'Type', 'axes');
    for i = 1:numel(axes_list)
        ax = axes_list(i);
        texts = {get_text_str(ax.Title), get_text_str(ax.XLabel)};
        for yk = 1:numel(ax.YAxis)
            texts{end+1} = get_text_str(ax.YAxis(yk).Label); %#ok<AGROW>
        end
        for t = 1:numel(texts)
            testCase.verifyEmpty(regexp(texts{t}, '[\x{0400}-\x{04FF}]', 'once'), ...
                sprintf('Cyrillic text found in %s axis label/title: %s', label, texts{t}));
        end
    end

    text_objs = findall(fig, 'Type', 'text');
    for i = 1:numel(text_objs)
        s = get_text_str(text_objs(i));
        testCase.verifyEmpty(regexp(s, '[\x{0400}-\x{04FF}]', 'once'), ...
            sprintf('Cyrillic text found in %s text annotation: %s', label, s));
    end

    legends = findall(fig, 'Type', 'legend');
    for i = 1:numel(legends)
        entries = cellstr(legends(i).String);
        for j = 1:numel(entries)
            testCase.verifyEmpty(regexp(entries{j}, '[\x{0400}-\x{04FF}]', 'once'), ...
                sprintf('Cyrillic text found in %s legend: %s', label, entries{j}));
        end
    end
end

function s = get_text_str(obj)
    if isempty(obj) || ~isprop(obj, 'String')
        s = '';
        return;
    end
    raw = obj.String;
    if iscell(raw)
        s = strjoin(cellstr(raw), ' ');
    else
        s = char(string(raw));
    end
end

function tf = isHeadlessGraphicsWarning(warn_msg, warn_id)
% Allow MATLAB's benign software-OpenGL fallback warning on headless CI runners.
    tf = contains(warn_id, 'OpenGL', 'IgnoreCase', true) || ...
         contains(warn_msg, 'Graphics acceleration hardware is unavailable', 'IgnoreCase', true);
end
