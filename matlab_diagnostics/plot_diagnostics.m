function fig_handles = plot_diagnostics(drilling_data, features_data, final_events, ...
    conn_mask, ECD, cuttings_load, packoff_index, MSE, config) %#ok<INUSD>
% PLOT_DIAGNOSTICS Generate publication-ready English diagnostic figures.
%
% Inputs:
%   drilling_data - struct with time vector and drilling parameter table
%   features_data - struct with observable diagnostic features
%   final_events  - table of aggregated Diagnostic Events
%   conn_mask     - logical vector [Nx1], true during planned pipe Connections
%   ECD           - Equivalent Circulating Density [g/cm^3]
%   cuttings_load - Annular Cuttings Load [m^3]
%   packoff_index - Dimensionless Pack-off Index [-]
%   MSE           - Mechanical Specific Energy [MPa]
%   config        - optional configuration struct (defaults to get_default_config())
%
% Output:
%   fig_handles   - struct with figure handles:
%                     .timeseries    - 6-panel drilling & diagnostic time series
%                     .risk_timeline - Risk Score and canonical class timeline

    if nargin < 9 || isempty(config)
        config = get_default_config();
    end

    [packoff_threshold, risk_thresholds] = resolve_plot_thresholds(config);

    data = drilling_data.data;
    time = drilling_data.time;
    n = height(data);

    if nargin < 4 || isempty(conn_mask)
        conn_mask = false(n, 1);
    else
        conn_mask = logical(conn_mask(:));
    end

    if n >= 2
        dt = time(2) - time(1);
    else
        dt = minutes(15);
    end

    conn_intervals = mask_to_time_intervals(time, conn_mask, dt);
    event_intervals = events_to_time_intervals(final_events, dt);

    col_blue = [0.00, 0.45, 0.74];
    col_orange = [0.85, 0.33, 0.10];
    col_green = [0.13, 0.55, 0.13];
    col_red = [0.80, 0.15, 0.15];
    col_conn_shade = [0.82, 0.82, 0.82];
    col_evt_shade = [0.92, 0.25, 0.25];

    fig_handles = struct();

    %% Figure 1: Six-panel Diagnostic Time Series
    fig1 = figure('Position', [100, 100, 1400, 1380], 'Visible', 'off', 'Color', 'w');

    % Panel 1: Measured Depth and ROP
    ax1 = subplot(6, 1, 1);
    plot_shaded_dual_panel(ax1, time, data.MD, 'MD', 'MD (m)', ...
        data.ROP, 'ROP', 'ROP (m/h)', conn_intervals, event_intervals, ...
        col_blue, col_orange, col_conn_shade, col_evt_shade);
    title(ax1, 'Measured Depth (MD) and Rate of Penetration (ROP)', ...
        'FontSize', 11, 'FontWeight', 'bold');

    % Panel 2: Pit Volume and Formation Gas
    ax2 = subplot(6, 1, 2);
    plot_shaded_dual_panel(ax2, time, data.PitVolume, 'Pit Volume', 'Pit Volume (m^3)', ...
        data.Gas, 'Gas', 'Gas (%)', conn_intervals, event_intervals, ...
        col_blue, col_orange, col_conn_shade, col_evt_shade);
    title(ax2, 'Pit Volume and Formation Gas', ...
        'FontSize', 11, 'FontWeight', 'bold');

    % Panel 3: Standpipe Pressure and Surface Torque
    ax3 = subplot(6, 1, 3);
    plot_shaded_dual_panel(ax3, time, data.SPP, 'SPP', 'SPP (bar)', ...
        data.Torque, 'Torque', 'Torque (kN\cdotm)', conn_intervals, event_intervals, ...
        col_blue, col_orange, col_conn_shade, col_evt_shade);
    title(ax3, 'Standpipe Pressure (SPP) and Surface Torque', ...
        'FontSize', 11, 'FontWeight', 'bold');

    % Panel 4: Weight on Bit and Hookload
    ax4 = subplot(6, 1, 4);
    plot_shaded_dual_panel(ax4, time, data.WOB, 'WOB', 'WOB (t)', ...
        data.Hookload, 'Hookload', 'Hookload (t)', conn_intervals, event_intervals, ...
        col_blue, col_orange, col_conn_shade, col_evt_shade);
    title(ax4, 'Weight on Bit (WOB) and Hookload', ...
        'FontSize', 11, 'FontWeight', 'bold');

    % Panel 5: ECD vs Pore Pressure and Fracture Gradient
    ax5 = subplot(6, 1, 5);
    % Compute clean y-limits before drawing background shading
    all_dens = [ECD(:); data.PorePressure(:); data.FractureGradient(:)];
    all_dens = all_dens(isfinite(all_dens));
    d_min = min(all_dens);
    d_max = max(all_dens);
    d_pad = max(0.06, 0.12 * (d_max - d_min));
    yl_ecd = [floor((d_min - d_pad) * 20) / 20, ceil((d_max + d_pad) * 20) / 20];

    hold(ax5, 'on');
    ylim(ax5, yl_ecd);
    apply_interval_shading(ax5, conn_intervals, col_conn_shade, 0.45, 'Connection', true);
    apply_interval_shading(ax5, event_intervals, col_evt_shade, 0.22, 'Diagnostic Event', true);
    plot(ax5, time, ECD, '-', 'Color', col_blue, 'LineWidth', 1.8, 'DisplayName', 'ECD');
    plot(ax5, time, data.PorePressure, '--', 'Color', col_green, 'LineWidth', 1.4, 'DisplayName', 'Pore Pressure');
    plot(ax5, time, data.FractureGradient, '--', 'Color', col_red, 'LineWidth', 1.4, 'DisplayName', 'Fracture Gradient');
    hold(ax5, 'off');
    xlim(ax5, [time(1), time(end)]);
    ylabel(ax5, 'Density (g/cm^3)', 'FontSize', 10);
    title(ax5, 'Equivalent Circulating Density (ECD), Pore Pressure, and Fracture Gradient', ...
        'FontSize', 11, 'FontWeight', 'bold');
    legend(ax5, 'Location', 'northeast', 'NumColumns', 2, 'FontSize', 8.5);
    grid(ax5, 'on');

    % Panel 6: Cuttings Load and Pack-off Index
    ax6 = subplot(6, 1, 6);
    plot_shaded_dual_panel(ax6, time, cuttings_load, 'Cuttings Load', 'Cuttings Load (m^3)', ...
        packoff_index, 'Pack-off Index', 'Pack-off Index (-)', conn_intervals, event_intervals, ...
        col_blue, col_orange, col_conn_shade, col_evt_shade);
    yyaxis(ax6, 'right');
    hold(ax6, 'on');
    plot(ax6, [time(1), time(end)], [packoff_threshold, packoff_threshold], '--', ...
        'Color', col_red, 'LineWidth', 1.2, ...
        'DisplayName', sprintf('Pack-off Threshold (%s)', format_packoff_threshold(packoff_threshold)));
    yl_po = ylim(ax6);
    ylim(ax6, [min(0, yl_po(1)), max(packoff_threshold * 1.15, yl_po(2))]);
    hold(ax6, 'off');
    xlabel(ax6, 'Time', 'FontSize', 10);
    title(ax6, 'Annular Cuttings Load and Pack-off Index', ...
        'FontSize', 11, 'FontWeight', 'bold');

    sgtitle(fig1, 'Drilling Diagnostics Time Series (Shaded: Connections & Diagnostic Events)', ...
        'FontSize', 13, 'FontWeight', 'bold');

    fig_handles.timeseries = fig1;

    %% Figure 2: Diagnostic Event Risk Score and Class Timeline
    fig2 = figure('Position', [100, 100, 1200, 720], 'Visible', 'off', 'Color', 'w');

    if ~isempty(final_events) && istable(final_events) && height(final_events) > 0
        canonical_classes = {'kick', 'losses', 'packoff', 'stuck'};
        class_colors = [ ...
            0.84, 0.19, 0.15; ... % kick (red)
            0.12, 0.47, 0.71; ... % losses (blue)
            0.95, 0.56, 0.05; ... % packoff (amber)
            0.49, 0.18, 0.56];    % stuck (purple)

        % Subplot 1: Risk Score bars across full simulation window
        ax_r1 = subplot(2, 1, 1);
        hold(ax_r1, 'on');
        ylim(ax_r1, [0, max(112, max(risk_thresholds) + 10)]);
        apply_interval_shading(ax_r1, conn_intervals, col_conn_shade, 0.30, 'Connection', false);

        bar_min_half_width = hours(1.25);
        for i = 1:height(final_events)
            evt = final_events(i, :);
            cls_idx = find(strcmp(canonical_classes, char(evt.event_type(1))), 1, 'first');
            if isempty(cls_idx)
                bar_col = [0.40, 0.40, 0.40];
            else
                bar_col = class_colors(cls_idx, :);
            end

            t_start = evt.start_time;
            t_end = evt.end_time;
            t_mid = t_start + (t_end - t_start) / 2;
            half_w = max(bar_min_half_width, (t_end - t_start) / 2);

            patch(ax_r1, [t_mid - half_w, t_mid + half_w, t_mid + half_w, t_mid - half_w], ...
                [0, 0, evt.risk_score, evt.risk_score], bar_col, ...
                'FaceAlpha', 0.85, 'EdgeColor', bar_col * 0.65, 'LineWidth', 1.0, ...
                'HandleVisibility', 'off');

            text(ax_r1, t_mid, min(106, evt.risk_score + 2.5), ...
                sprintf('%.1f (%s)', evt.risk_score, char(evt.event_type(1))), ...
                'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
                'FontSize', 9, 'FontWeight', 'bold', 'Color', [0.15, 0.15, 0.15]);
        end

        plot(ax_r1, [time(1), time(end)], [risk_thresholds(1), risk_thresholds(1)], ':', ...
            'Color', [0.45, 0.45, 0.45], 'LineWidth', 1.0, ...
            'DisplayName', sprintf('Medium Threshold (%g)', risk_thresholds(1)));
        plot(ax_r1, [time(1), time(end)], [risk_thresholds(2), risk_thresholds(2)], '--', ...
            'Color', [0.85, 0.45, 0.10], 'LineWidth', 1.0, ...
            'DisplayName', sprintf('High Threshold (%g)', risk_thresholds(2)));
        plot(ax_r1, [time(1), time(end)], [risk_thresholds(3), risk_thresholds(3)], '--', ...
            'Color', [0.80, 0.15, 0.15], 'LineWidth', 1.1, ...
            'DisplayName', sprintf('Critical Threshold (%g)', risk_thresholds(3)));
        hold(ax_r1, 'off');

        xlim(ax_r1, [time(1), time(end)]);
        ylabel(ax_r1, 'Risk Score (0-100)', 'FontSize', 10);
        title(ax_r1, 'Diagnostic Event Risk Score Timeline', 'FontSize', 12, 'FontWeight', 'bold');
        legend(ax_r1, 'Location', 'southoutside', 'Orientation', 'horizontal', 'FontSize', 8.5);
        grid(ax_r1, 'on');

        % Subplot 2: Canonical Diagnostic Event intervals
        ax_r2 = subplot(2, 1, 2);
        hold(ax_r2, 'on');
        ylim(ax_r2, [0.4, numel(canonical_classes) + 0.6]);
        apply_interval_shading(ax_r2, conn_intervals, col_conn_shade, 0.35, 'Connection', true);

        for i = 1:height(final_events)
            evt = final_events(i, :);
            cls_idx = find(strcmp(canonical_classes, char(evt.event_type(1))), 1, 'first');
            if isempty(cls_idx)
                continue;
            end
            t_start = evt.start_time;
            t_end = max(evt.end_time, evt.start_time + dt);
            y_lo = cls_idx - 0.25;
            y_hi = cls_idx + 0.25;

            patch(ax_r2, [t_start, t_end, t_end, t_start], [y_lo, y_lo, y_hi, y_hi], ...
                class_colors(cls_idx, :), 'FaceAlpha', 0.85, ...
                'EdgeColor', class_colors(cls_idx, :) * 0.6, 'LineWidth', 1.0, ...
                'HandleVisibility', 'off');
        end
        hold(ax_r2, 'off');

        xlim(ax_r2, [time(1), time(end)]);
        yticks(ax_r2, 1:numel(canonical_classes));
        yticklabels(ax_r2, canonical_classes);
        ylabel(ax_r2, 'Canonical Event Class', 'FontSize', 10);
        xlabel(ax_r2, 'Time', 'FontSize', 10);
        title(ax_r2, 'Detected Diagnostic Event Intervals by Canonical Class', ...
            'FontSize', 12, 'FontWeight', 'bold');
        legend(ax_r2, 'Location', 'northeast', 'FontSize', 8.5);
        grid(ax_r2, 'on');
    else
        ax_empty = axes(fig2);
        text(ax_empty, 0.5, 0.5, 'No Diagnostic Events detected', ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'middle', ...
            'FontSize', 14, 'FontWeight', 'bold', 'Color', [0.25, 0.25, 0.25]);
        title(ax_empty, 'Diagnostic Event Risk Timeline', 'FontSize', 12, 'FontWeight', 'bold');
        axis(ax_empty, 'off');
    end

    fig_handles.risk_timeline = fig2;

    if is_verbose_logging(config)
        fprintf('    Diagnostic plots generated successfully\n');
    end
end

function plot_shaded_dual_panel(ax, time, y_left, left_name, left_label, ...
    y_right, right_name, right_label, conn_intervals, event_intervals, ...
    col_left, col_right, col_conn, col_evt)
% Plot a dual y-axis time-series panel with Connection & Diagnostic Event shading behind curves.
    yyaxis(ax, 'left');
    h_probe = plot(ax, time, y_left);
    yl_left = ylim(ax);
    delete(h_probe);
    ylim(ax, yl_left);

    apply_interval_shading(ax, conn_intervals, col_conn, 0.45, 'Connection', false);
    apply_interval_shading(ax, event_intervals, col_evt, 0.18, 'Diagnostic Event', false);

    hold(ax, 'on');
    plot(ax, time, y_left, '-', 'Color', col_left, 'LineWidth', 1.6, 'DisplayName', left_name);
    hold(ax, 'off');
    ylabel(ax, left_label, 'FontSize', 10);
    ax.YColor = col_left;

    yyaxis(ax, 'right');
    plot(ax, time, y_right, '-', 'Color', col_right, 'LineWidth', 1.1, 'DisplayName', right_name);
    ylabel(ax, right_label, 'FontSize', 10);
    ax.YColor = col_right;

    xlim(ax, [time(1), time(end)]);
    grid(ax, 'on');
end

function intervals = mask_to_time_intervals(time, mask, dt)
    intervals = datetime.empty(0, 2);
    if isempty(mask) || ~any(mask)
        return;
    end
    transitions = diff([false; mask(:); false]);
    starts = find(transitions == 1);
    ends = find(transitions == -1) - 1;
    n_seg = numel(starts);
    intervals = NaT(n_seg, 2);
    half_dt = dt / 2;
    for k = 1:n_seg
        t1 = max(time(1), time(starts(k)) - half_dt);
        t2 = min(time(end), time(ends(k)) + half_dt);
        if t2 <= t1
            t2 = t1 + dt;
        end
        intervals(k, 1) = t1;
        intervals(k, 2) = t2;
    end
end

function intervals = events_to_time_intervals(final_events, dt)
    intervals = datetime.empty(0, 2);
    if isempty(final_events) || ~istable(final_events) || height(final_events) == 0
        return;
    end
    n_evt = height(final_events);
    intervals = NaT(n_evt, 2);
    for k = 1:n_evt
        t1 = final_events.start_time(k);
        t2 = final_events.end_time(k);
        if t2 <= t1
            t2 = t1 + dt;
        end
        intervals(k, 1) = t1;
        intervals(k, 2) = t2;
    end
end

function apply_interval_shading(ax, intervals, face_color, face_alpha, label_name, show_in_legend)
    if isempty(intervals)
        return;
    end

    yl = ylim(ax);
    ylim(ax, yl);
    was_held = ishold(ax);
    hold(ax, 'on');

    n_int = size(intervals, 1);
    for k = 1:n_int
        t1 = intervals(k, 1);
        t2 = intervals(k, 2);
        if show_in_legend && k == 1
            patch(ax, [t1, t2, t2, t1], [yl(1), yl(1), yl(2), yl(2)], ...
                face_color, 'FaceAlpha', face_alpha, 'EdgeColor', 'none', ...
                'DisplayName', label_name, 'HandleVisibility', 'on');
        else
            patch(ax, [t1, t2, t2, t1], [yl(1), yl(1), yl(2), yl(2)], ...
                face_color, 'FaceAlpha', face_alpha, 'EdgeColor', 'none', ...
                'HandleVisibility', 'off');
        end
    end

    if ~was_held
        hold(ax, 'off');
    end
end

function [packoff_threshold, risk_thresholds] = resolve_plot_thresholds(config)
    defaults = get_default_config();
    packoff_threshold = defaults.thresholds.packoff_index;
    risk_thresholds = defaults.risk.thresholds;

    if isfield(config, 'thresholds') && isstruct(config.thresholds) && ...
            isfield(config.thresholds, 'packoff_index') && ~isempty(config.thresholds.packoff_index)
        packoff_threshold = config.thresholds.packoff_index;
    end

    if isfield(config, 'risk') && isstruct(config.risk) && ...
            isfield(config.risk, 'thresholds') && numel(config.risk.thresholds) == 3
        risk_thresholds = config.risk.thresholds;
    end
end

function label = format_packoff_threshold(val)
    if abs(val - round(val, 1)) < 1e-9
        label = sprintf('%.1f', val);
    else
        label = sprintf('%g', val);
    end
end
