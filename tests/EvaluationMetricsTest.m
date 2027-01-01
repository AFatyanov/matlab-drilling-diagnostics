classdef EvaluationMetricsTest < matlab.unittest.TestCase
% EVALUATIONMETRICSTEST Unit tests for isolated post-diagnosis evaluation
% matching Diagnostic Events against simulator Complications.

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
        function testExactAndToleranceBoundaryMatching(testCase)
            config = get_default_config();
            config.simulation.dt_minutes = 15;
            config.evaluation.tolerance_steps = 2; % +/- 30 min

            t0 = datetime('2026-06-01 00:00:00');

            % Ground truth: 3 events across distinct canonical classes
            complications = makeComplicationsTable( ...
                [t0 + hours(10); t0 + hours(20); t0 + hours(30)], ...
                [t0 + hours(12); t0 + hours(22); t0 + hours(32)], ...
                {'kick'; 'losses'; 'packoff'});

            % Predictions:
            %  1) kick: exact overlap [10:30, 12:30] -> TP
            %  2) losses: ends exactly 30 min before GT starts [18:00, 19:30] -> TP (on boundary)
            %  3) packoff: starts 45 min after GT ends [32:45, 34:00] -> FP + FN (outside 30 min)
            final_events = makeEventsTable( ...
                [t0 + hours(10.5); t0 + hours(18); t0 + hours(32.75)], ...
                [t0 + hours(12.5); t0 + hours(19.5); t0 + hours(34)], ...
                {'kick'; 'losses'; 'packoff'});

            eval_res = evaluate_detections(final_events, complications, config);

            testCase.verifyTrue(isstruct(eval_res));
            testCase.verifyTrue(istable(eval_res.per_type));
            testCase.verifyTrue(isstruct(eval_res.overall));

            % Kick: TP=1, FP=0, FN=0
            kick_row = getTypeRow(eval_res.per_type, 'kick');
            testCase.verifyEqual(kick_row.TP, 1);
            testCase.verifyEqual(kick_row.FP, 0);
            testCase.verifyEqual(kick_row.FN, 0);
            testCase.verifyEqual(kick_row.F1, 1.0, 'AbsTol', 1e-12);

            % Losses (boundary match at exactly 30 min): TP=1, FP=0, FN=0
            loss_row = getTypeRow(eval_res.per_type, 'losses');
            testCase.verifyEqual(loss_row.TP, 1);
            testCase.verifyEqual(loss_row.FP, 0);
            testCase.verifyEqual(loss_row.FN, 0);

            % Packoff (outside 30 min tolerance): TP=0, FP=1, FN=1
            pack_row = getTypeRow(eval_res.per_type, 'packoff');
            testCase.verifyEqual(pack_row.TP, 0);
            testCase.verifyEqual(pack_row.FP, 1);
            testCase.verifyEqual(pack_row.FN, 1);
            testCase.verifyEqual(pack_row.Precision, 0.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(pack_row.Recall, 0.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(pack_row.F1, 0.0, 'AbsTol', 1e-12);

            % Overall micro metrics: TP=2, FP=1, FN=1 -> P=2/3, R=2/3, F1=2/3
            testCase.verifyEqual(eval_res.overall.TP, 2);
            testCase.verifyEqual(eval_res.overall.FP, 1);
            testCase.verifyEqual(eval_res.overall.FN, 1);
            testCase.verifyEqual(eval_res.overall.Precision, 2/3, 'AbsTol', 1e-12);
            testCase.verifyEqual(eval_res.overall.Recall, 2/3, 'AbsTol', 1e-12);
            testCase.verifyEqual(eval_res.overall.F1, 2/3, 'AbsTol', 1e-12);

            % Shrinking tolerance to 1 step (15 min) rejects the 30-min boundary match
            strict_cfg = config;
            strict_cfg.evaluation.tolerance_steps = 1;
            strict_res = evaluate_detections(final_events, complications, strict_cfg);
            strict_loss = getTypeRow(strict_res.per_type, 'losses');
            testCase.verifyEqual(strict_loss.TP, 0);
            testCase.verifyEqual(strict_loss.FP, 1);
            testCase.verifyEqual(strict_loss.FN, 1);
        end

        function testOneToOneGreedyMatchingEnforcesUniqueAssignments(testCase)
            config = get_default_config();
            config.evaluation.tolerance_steps = 2;
            t0 = datetime('2026-06-01 00:00:00');

            % Case A: 2 predictions overlap 1 ground-truth kick -> TP=1, FP=1, FN=0
            gt_a = makeComplicationsTable(t0 + hours(10), t0 + hours(14), {'kick'});
            pred_a = makeEventsTable( ...
                [t0 + hours(10); t0 + hours(12)], ...
                [t0 + hours(11.5); t0 + hours(14)], ...
                {'kick'; 'kick'});

            res_a = evaluate_detections(pred_a, gt_a, config);
            row_a = getTypeRow(res_a.per_type, 'kick');
            testCase.verifyEqual(row_a.TP, 1);
            testCase.verifyEqual(row_a.FP, 1);
            testCase.verifyEqual(row_a.FN, 0);
            testCase.verifyEqual(row_a.Precision, 0.5, 'AbsTol', 1e-12);
            testCase.verifyEqual(row_a.Recall, 1.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(row_a.F1, 2/3, 'AbsTol', 1e-12);

            % Case B: 1 long prediction overlaps 2 ground-truth losses -> TP=1, FP=0, FN=1
            gt_b = makeComplicationsTable( ...
                [t0 + hours(10); t0 + hours(13)], ...
                [t0 + hours(11); t0 + hours(14)], ...
                {'losses'; 'losses'});
            pred_b = makeEventsTable(t0 + hours(10), t0 + hours(14), {'losses'});

            res_b = evaluate_detections(pred_b, gt_b, config);
            row_b = getTypeRow(res_b.per_type, 'losses');
            testCase.verifyEqual(row_b.TP, 1);
            testCase.verifyEqual(row_b.FP, 0);
            testCase.verifyEqual(row_b.FN, 1);
            testCase.verifyEqual(row_b.Precision, 1.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(row_b.Recall, 0.5, 'AbsTol', 1e-12);
            testCase.verifyEqual(row_b.F1, 2/3, 'AbsTol', 1e-12);
        end

        function testStuckSubtypesMapToCanonicalStuckClassAndTypeMismatchesDoNotMatch(testCase)
            config = get_default_config();
            config.evaluation.tolerance_steps = 2;
            t0 = datetime('2026-06-01 00:00:00');

            % Both stuck_mechanical and stuck_differential must map to canonical 'stuck'
            gt = makeComplicationsTable( ...
                [t0 + hours(10); t0 + hours(30); t0 + hours(50)], ...
                [t0 + hours(12); t0 + hours(32); t0 + hours(52)], ...
                {'stuck_mechanical'; 'stuck_differential'; 'losses'});

            % Two canonical 'stuck' detections + one misclassified 'kick' overlapping 'losses'
            pred = makeEventsTable( ...
                [t0 + hours(10.25); t0 + hours(29.75); t0 + hours(50)], ...
                [t0 + hours(12); t0 + hours(32); t0 + hours(52)], ...
                {'stuck'; 'stuck'; 'kick'});

            res = evaluate_detections(pred, gt, config);

            stuck_row = getTypeRow(res.per_type, 'stuck');
            testCase.verifyEqual(stuck_row.TP, 2);
            testCase.verifyEqual(stuck_row.FP, 0);
            testCase.verifyEqual(stuck_row.FN, 0);
            testCase.verifyEqual(stuck_row.F1, 1.0, 'AbsTol', 1e-12);

            % Misclassified 'kick' over 'losses' -> kick FP=1, losses FN=1
            kick_row = getTypeRow(res.per_type, 'kick');
            loss_row = getTypeRow(res.per_type, 'losses');
            testCase.verifyEqual(kick_row.TP, 0);
            testCase.verifyEqual(kick_row.FP, 1);
            testCase.verifyEqual(loss_row.TP, 0);
            testCase.verifyEqual(loss_row.FN, 1);

            testCase.verifyEqual(res.overall.TP, 2);
            testCase.verifyEqual(res.overall.FP, 1);
            testCase.verifyEqual(res.overall.FN, 1);
        end

        function testZeroEventEdgeCasesReturnFiniteWellFormedMetrics(testCase)
            config = get_default_config();
            t0 = datetime('2026-06-01 00:00:00');

            empty_events = table();
            empty_comps = table();

            % Both empty (Control Scenario with zero FP)
            res_empty = evaluate_detections(empty_events, empty_comps, config);
            testCase.verifyEqual(height(res_empty.per_type), 4);
            testCase.verifyEqual(res_empty.overall.TP, 0);
            testCase.verifyEqual(res_empty.overall.FP, 0);
            testCase.verifyEqual(res_empty.overall.FN, 0);
            testCase.verifyTrue(isfinite(res_empty.overall.Precision));
            testCase.verifyTrue(isfinite(res_empty.overall.Recall));
            testCase.verifyTrue(isfinite(res_empty.overall.F1));

            % Predictions only (pure false positives)
            pred_only = makeEventsTable(t0 + hours(5), t0 + hours(6), {'kick'});
            res_fp = evaluate_detections(pred_only, empty_comps, config);
            testCase.verifyEqual(res_fp.overall.TP, 0);
            testCase.verifyEqual(res_fp.overall.FP, 1);
            testCase.verifyEqual(res_fp.overall.FN, 0);
            testCase.verifyEqual(res_fp.overall.Precision, 0.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(res_fp.overall.F1, 0.0, 'AbsTol', 1e-12);

            % Ground truth only (pure false negatives)
            gt_only = makeComplicationsTable(t0 + hours(5), t0 + hours(6), {'packoff'});
            res_fn = evaluate_detections(empty_events, gt_only, config);
            testCase.verifyEqual(res_fn.overall.TP, 0);
            testCase.verifyEqual(res_fn.overall.FP, 0);
            testCase.verifyEqual(res_fn.overall.FN, 1);
            testCase.verifyEqual(res_fn.overall.Recall, 0.0, 'AbsTol', 1e-12);
            testCase.verifyEqual(res_fn.overall.F1, 0.0, 'AbsTol', 1e-12);
        end
    end
end

function tbl = makeComplicationsTable(start_times, end_times, types)
    n = numel(start_times);
    tbl = table( ...
        start_times(:), ...
        end_times(:), ...
        repmat(2500, n, 1), ...
        types(:), ...
        repmat({'test'}, n, 1), ...
        repmat(50, n, 1), ...
        'VariableNames', {'start_time', 'end_time', 'start_md', 'type', 'mechanism', 'severity'});
end

function tbl = makeEventsTable(start_times, end_times, event_types)
    n = numel(start_times);
    tbl = table( ...
        start_times(:), ...
        end_times(:), ...
        repmat(2500, n, 1), ...
        event_types(:), ...
        repmat(75, n, 1), ...
        repmat({'high'}, n, 1), ...
        repmat({'high'}, n, 1), ...
        repmat(0.75, n, 1), ...
        repmat({'test'}, n, 1), ...
        'VariableNames', {'start_time', 'end_time', 'start_md', 'event_type', ...
                          'risk_score', 'confidence_level', 'severity', ...
                          'severity_score', 'explanation'});
end

function row = getTypeRow(per_type, event_type)
    idx = find(strcmp(per_type.event_type, event_type), 1, 'first');
    assert(~isempty(idx), sprintf('Missing event_type "%s" in per_type table.', event_type));
    row = per_type(idx, :);
end
