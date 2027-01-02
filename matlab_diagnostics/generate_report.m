function report_text = generate_report(drilling_data, final_events, conn_table, complications, evaluation, verbose)
% GENERATE_REPORT Generate an English diagnostic summary report.
%
% Syntax:
%   report_text = generate_report(drilling_data, final_events, conn_table, complications)
%   report_text = generate_report(drilling_data, final_events, conn_table, complications, evaluation)
%   report_text = generate_report(drilling_data, final_events, conn_table, complications, evaluation, verbose)
%
% Inputs:
%   drilling_data - struct containing simulation time vector, parameter table,
%                   and optional scenario metadata
%   final_events  - table of aggregated Diagnostic Events
%   conn_table    - table of detected pipe Connection intervals
%   complications - table of simulator Complication ground-truth records
%   evaluation    - optional struct from evaluate_detections() containing
%                   post-diagnosis Evaluation Metric results (TP, FP, FN,
%                   Precision, Recall, F1)
%   verbose       - optional logical flag or config struct controlling console
%                   logging (defaults to true)
%
% Output:
%   report_text   - char vector containing the formatted diagnostic report

    if nargin < 5
        evaluation = struct();
    end

    data = drilling_data.data;
    time = drilling_data.time;
    n_points = height(data);

    if n_points >= 2
        dt_min = minutes(time(2) - time(1));
    else
        dt_min = 15;
    end

    is_perturbed = true;
    if isfield(drilling_data, 'scenario') && isstruct(drilling_data.scenario) && ...
            isfield(drilling_data.scenario, 'enable_perturbations') && ...
            ~isempty(drilling_data.scenario.enable_perturbations)
        is_perturbed = logical(drilling_data.scenario.enable_perturbations);
    end

    if is_perturbed
        scenario_label = 'Perturbed Scenario (physical Scenario Perturbations enabled)';
    else
        scenario_label = 'Control Scenario (Scenario Perturbations disabled; nominal drilling)';
    end

    report = {};
    report{end+1} = '============================================================';
    report{end+1} = 'DRILLING COMPLICATIONS DIAGNOSTIC SUMMARY REPORT';
    report{end+1} = '============================================================';
    report{end+1} = '';
    report{end+1} = sprintf('Generated: %s', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm')));
    report{end+1} = sprintf('Scenario Mode: %s', scenario_label);
    report{end+1} = '';

    %% Simulation Overview
    report{end+1} = '--- SIMULATION OVERVIEW ---';
    report{end+1} = sprintf('Simulation window: %s to %s', ...
        char(datetime(time(1), 'Format', 'yyyy-MM-dd HH:mm')), ...
        char(datetime(time(end), 'Format', 'yyyy-MM-dd HH:mm')));
    report{end+1} = sprintf('Duration: %.1f days (%d samples at %.0f-minute intervals)', ...
        hours(time(end) - time(1)) / 24, n_points, dt_min);
    report{end+1} = sprintf('Measured depth (MD): %.1f to %.1f m (drilled %.1f m)', ...
        min(data.MD), max(data.MD), max(data.MD) - min(data.MD));

    drilling_rop = data.ROP(data.ROP > 0);
    drilling_wob = data.WOB(data.WOB > 0);
    drilling_tq = data.Torque(data.Torque > 2);
    if ~isempty(drilling_rop)
        report{end+1} = sprintf('Mean drilling ROP: %.1f m/h', mean(drilling_rop));
    end
    if ~isempty(drilling_wob)
        report{end+1} = sprintf('Mean drilling WOB: %.1f t', mean(drilling_wob));
    end
    if ~isempty(drilling_tq)
        report{end+1} = sprintf('Mean drilling Torque: %.1f kN*m', mean(drilling_tq));
    end
    report{end+1} = sprintf('Mud weight range: %.2f - %.2f g/cm^3', ...
        min(data.MudWeight), max(data.MudWeight));
    report{end+1} = '';

    %% Pipe Connections
    if ~isempty(conn_table) && istable(conn_table) && height(conn_table) > 0
        total_conn_min = sum(conn_table.duration_min);
        report{end+1} = '--- PIPE CONNECTIONS ---';
        report{end+1} = sprintf('Detected Connections: %d', height(conn_table));
        report{end+1} = sprintf('Mean Connection duration: %.1f min', mean(conn_table.duration_min));
        report{end+1} = sprintf('Total Connection time: %.1f h (%.1f%% of timeline)', ...
            total_conn_min / 60, total_conn_min / (n_points * dt_min) * 100);
        report{end+1} = '';
    end

    %% Simulator Complications (Ground Truth)
    report{end+1} = '--- SIMULATOR COMPLICATIONS (GROUND TRUTH) ---';
    if isempty(complications) || ~istable(complications) || height(complications) == 0
        report{end+1} = 'Triggered Complications: 0';
    else
        report{end+1} = sprintf('Triggered Complications: %d', height(complications));
        for i = 1:height(complications)
            comp = complications(i, :);
            report{end+1} = sprintf('  %d. %s [%s to %s | MD %.1f m | mechanism: %s | trigger intensity: %.1f]', ...
                i, char(comp.type(1)), ...
                char(datetime(comp.start_time, 'Format', 'yyyy-MM-dd HH:mm')), ...
                char(datetime(comp.end_time, 'Format', 'yyyy-MM-dd HH:mm')), ...
                comp.start_md, char(comp.mechanism(1)), comp.severity);
        end
    end
    report{end+1} = '';

    %% Detected Diagnostic Events
    report{end+1} = '--- DETECTED DIAGNOSTIC EVENTS ---';
    report{end+1} = 'Note: Risk Score [0-100] is an aggregate severity/confidence indicator from';
    report{end+1} = 'observable signals alone; it is NOT an Evaluation Metric or detection accuracy.';
    report{end+1} = '';

    if isempty(final_events) || ~istable(final_events) || height(final_events) == 0
        report{end+1} = 'No Diagnostic Events detected.';
        report{end+1} = '';
    else
        report{end+1} = sprintf('Total Diagnostic Events: %d', height(final_events));
        report{end+1} = '';

        for i = 1:height(final_events)
            evt = final_events(i, :);
            report{end+1} = sprintf('Diagnostic Event %d:', i);
            report{end+1} = sprintf('  Event Type: %s', char(evt.event_type(1)));
            report{end+1} = sprintf('  Start Time: %s', char(datetime(evt.start_time, 'Format', 'yyyy-MM-dd HH:mm')));
            report{end+1} = sprintf('  End Time:   %s', char(datetime(evt.end_time, 'Format', 'yyyy-MM-dd HH:mm')));
            report{end+1} = sprintf('  Start MD:   %.1f m', evt.start_md);
            report{end+1} = sprintf('  Risk Score: %.1f/100 (%s)', evt.risk_score, char(evt.severity(1)));
            report{end+1} = sprintf('  Confidence: %s', char(evt.confidence_level(1)));
            if ismember('severity_score', final_events.Properties.VariableNames)
                report{end+1} = sprintf('  Severity:   %.2f', evt.severity_score);
            end
            report{end+1} = sprintf('  Explanation: %s', char(evt.explanation(1)));
            report{end+1} = '';
        end

        report{end+1} = '--- DIAGNOSTIC EVENT COUNTS BY CANONICAL CLASS ---';
        unique_types = unique(final_events.event_type, 'stable');
        for i = 1:numel(unique_types)
            type_count = sum(strcmp(final_events.event_type, unique_types{i}));
            report{end+1} = sprintf('  %-10s : %d', unique_types{i}, type_count);
        end
        report{end+1} = '';
    end

    %% Post-Diagnosis Evaluation Metrics
    if isstruct(evaluation) && isfield(evaluation, 'per_type') && isfield(evaluation, 'overall')
        report{end+1} = '--- POST-DIAGNOSIS EVALUATION METRICS (OFFLINE VALIDATION) ---';
        report{end+1} = 'Computed strictly after diagnosis by 1-to-1 interval-overlap matching of';
        report{end+1} = 'Diagnostic Events against simulator Complications (ADR-0001).';
        if isfield(evaluation, 'tolerance_minutes') && isfield(evaluation, 'tolerance_steps')
            report{end+1} = sprintf('Matching tolerance: +/- %d steps (+/- %.0f min)', ...
                evaluation.tolerance_steps, evaluation.tolerance_minutes);
        end
        report{end+1} = '';
        report{end+1} = sprintf('%-12s %4s %4s %4s %10s %10s %10s', ...
            'Class', 'TP', 'FP', 'FN', 'Precision', 'Recall', 'F1');
        report{end+1} = repmat('-', 1, 60);

        pt = evaluation.per_type;
        for i = 1:height(pt)
            report{end+1} = sprintf('%-12s %4d %4d %4d %10.3f %10.3f %10.3f', ...
                char(pt.event_type(i)), pt.TP(i), pt.FP(i), pt.FN(i), ...
                pt.Precision(i), pt.Recall(i), pt.F1(i));
        end
        report{end+1} = repmat('-', 1, 60);
        ov = evaluation.overall;
        report{end+1} = sprintf('%-12s %4d %4d %4d %10.3f %10.3f %10.3f', ...
            'OVERALL', ov.TP, ov.FP, ov.FN, ov.Precision, ov.Recall, ov.F1);
        report{end+1} = '';
    end

    %% Scope and Limitations
    report{end+1} = '--- SCOPE AND LIMITATIONS ---';
    report{end+1} = '1. Offline/batch synthetic benchmark prototype (MATLAB R2020a+, zero external toolboxes).';
    report{end+1} = '2. Single-pass simulation with simplified hydraulics and binary rig states (Drilling vs Connection).';
    report{end+1} = '3. Evaluation Metrics reflect synthetic benchmark scenarios and require field calibration before real-rig use.';
    report{end+1} = '4. Real-time streaming (WITSML), coupled step-by-step feedback, and ML adaptation are out of scope.';
    report{end+1} = '';

    report{end+1} = '============================================================';
    report{end+1} = 'END OF REPORT';
    report{end+1} = '============================================================';

    report_text = strjoin(report, '\n');

    if nargin < 6 || is_verbose_logging(verbose)
        fprintf('    Summary report generated: %d lines\n', numel(report));
    end
end
