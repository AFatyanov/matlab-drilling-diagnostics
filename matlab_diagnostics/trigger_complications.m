function complications = trigger_complications(drilling_data, ECD, cuttings_load, ...
    packoff_index, MSE, conn_mask, config) %#ok<INUSD>
% TRIGGER_COMPLICATIONS Trigger downhole complications from physical wellbore criteria.
%
% Inputs:
%   drilling_data - struct with synthetic drilling time series (.time, .data, optional .formations)
%   ECD           - Equivalent Circulating Density [Nx1], g/cm^3
%   cuttings_load - cumulative annular cuttings load [Nx1], m^3
%   packoff_index - dimensionless Pack-off Index [Nx1]
%   MSE           - Mechanical Specific Energy [Nx1], MPa
%   conn_mask     - logical Connection mask [Nx1]
%   config        - configuration struct
%
% Output:
%   complications - table of triggered physical Complication records
%
% Physical trigger rules:
%   Kick:                 ECD < PorePressure - kick_margin (sustained)
%   Losses:               ECD > FractureGradient + loss_margin (sustained)
%   Pack-off:             packoff_index > threshold + rising SPP/Torque + falling ROP
%   Stuck (mechanical):   packoff_index > 1.2 + high Torque + sustained low ROP
%   Stuck (differential): ECD - PorePressure > diff_stick_margin + sustained stationary + permeable

    data = drilling_data.data;
    n_points = height(data);

    % Trigger thresholds from configuration
    kick_margin = config.thresholds.kick_margin;
    loss_margin = config.thresholds.loss_margin;
    packoff_threshold = config.thresholds.packoff_index;
    diff_stick_margin = config.thresholds.diff_stick_margin;
    min_duration = config.detectors.min_event_points;

    % Initialize empty complications table with typed columns
    complications = table( ...
        datetime.empty(0, 1), ...
        datetime.empty(0, 1), ...
        double.empty(0, 1), ...
        cell.empty(0, 1), ...
        cell.empty(0, 1), ...
        double.empty(0, 1), ...
        'VariableNames', {'start_time', 'end_time', 'start_md', 'type', 'mechanism', 'severity'});

    % Window for persistence checks; start at >= 9 so i-8 lag indices remain >= 1
    window = 8;
    start_idx = max(window, 9);
    if n_points < start_idx
        fprintf('    Triggered complications: 0\n');
        return;
    end

    cooldown_min = 30;

    for i = start_idx:n_points
        % Skip planned Connections
        if conn_mask(i)
            continue;
        end

        % === KICK: ECD < PorePressure - kick_margin ===
        kick_drawdown = data.PorePressure(i) - ECD(i);
        if kick_drawdown > kick_margin
            kick_count = 0;
            for j = (i - window + 1):i
                if ~conn_mask(j) && (data.PorePressure(j) - ECD(j)) > kick_margin
                    kick_count = kick_count + 1;
                end
            end

            if kick_count >= min_duration
                severity = min(100, kick_drawdown * 500);
                end_idx = min(n_points, i + 5);
                complications = record_complication(complications, ...
                    drilling_data.time(i), drilling_data.time(end_idx), ...
                    data.MD(i), 'kick', 'influx', severity, cooldown_min);
            end
        end

        % === LOSSES: ECD > FractureGradient + loss_margin ===
        loss_overpressure = ECD(i) - data.FractureGradient(i);
        if loss_overpressure > loss_margin
            loss_count = 0;
            for j = (i - window + 1):i
                if ~conn_mask(j) && (ECD(j) - data.FractureGradient(j)) > loss_margin
                    loss_count = loss_count + 1;
                end
            end

            if loss_count >= min_duration
                severity = min(100, loss_overpressure * 400);
                end_idx = min(n_points, i + 5);
                complications = record_complication(complications, ...
                    drilling_data.time(i), drilling_data.time(end_idx), ...
                    data.MD(i), 'losses', 'fracture', severity, cooldown_min);
            end
        end

        % === PACK-OFF: packoff_index > threshold + SPP/Torque/ROP trends ===
        if packoff_index(i) > packoff_threshold
            spp_trend = mean(data.SPP(i-4:i)) - mean(data.SPP(i-8:i-5));
            torque_trend = mean(data.Torque(i-4:i)) - mean(data.Torque(i-8:i-5));
            rop_trend = mean(data.ROP(i-4:i)) - mean(data.ROP(i-8:i-5));

            if spp_trend > 5 && torque_trend > 0.5 && rop_trend < -2
                severity = min(100, packoff_index(i) * 50);
                end_idx = min(n_points, i + 8);
                complications = record_complication(complications, ...
                    drilling_data.time(i), drilling_data.time(end_idx), ...
                    data.MD(i), 'packoff', 'cuttings_bed', severity, cooldown_min);
            end
        end

        % === STUCK (mechanical): packoff_index > 1.2 + high Torque + sustained low ROP ===
        if packoff_index(i) > 1.2 && data.Torque(i) > 18 && data.ROP(i) < 5
            rop_low_count = 0;
            for j = (i - window + 1):i
                if ~conn_mask(j) && data.ROP(j) < 5
                    rop_low_count = rop_low_count + 1;
                end
            end

            if rop_low_count >= min_duration
                severity = 85;
                end_idx = min(n_points, i + 10);
                complications = record_complication(complications, ...
                    drilling_data.time(i), drilling_data.time(end_idx), ...
                    data.MD(i), 'stuck_mechanical', 'mechanical', severity, cooldown_min);
            end
        end

        % === STUCK (differential): high overbalance + stationary + permeable zone ===
        overbalance = ECD(i) - data.PorePressure(i);
        stationary = data.ROP(i) < 0.5 && data.RPM(i) < 5;
        permeable = is_permeable_zone(drilling_data, data, i);

        if overbalance > diff_stick_margin && stationary && permeable
            stationary_count = 0;
            for j = (i - window + 1):i
                if ~conn_mask(j) && data.ROP(j) < 0.5 && data.RPM(j) < 5
                    stationary_count = stationary_count + 1;
                end
            end

            if stationary_count >= min_duration
                severity = 90;
                end_idx = min(n_points, i + 8);
                complications = record_complication(complications, ...
                    drilling_data.time(i), drilling_data.time(end_idx), ...
                    data.MD(i), 'stuck_differential', 'differential', severity, cooldown_min);
            end
        end
    end

    fprintf('    Triggered complications: %d\n', height(complications));
end

function complications = record_complication(complications, start_t, end_t, start_md, ...
    comp_type, mechanism, severity, cooldown_min)
% Extend an active complication of the same type if still within cooldown;
% otherwise append a new complication record.
    if ~isempty(complications)
        last_idx = find(strcmp(complications.type, comp_type), 1, 'last');
        if ~isempty(last_idx) && (start_t - complications.end_time(last_idx)) <= minutes(cooldown_min)
            if start_t > complications.end_time(last_idx)
                complications.end_time(last_idx) = start_t;
            end
            complications.severity(last_idx) = max(complications.severity(last_idx), severity);
            return;
        end
    end

    new_row = table(start_t, end_t, start_md, {comp_type}, {mechanism}, severity, ...
        'VariableNames', complications.Properties.VariableNames);
    complications = [complications; new_row];
end

function permeable = is_permeable_zone(drilling_data, data, idx)
    permeable = data.Gas(idx) > 1.5;
    if permeable
        return;
    end

    if isfield(drilling_data, 'formations') && istable(drilling_data.formations) && ...
            ~isempty(drilling_data.formations) && ...
            ismember('PermeabilityIndex', drilling_data.formations.Properties.VariableNames)
        formations = drilling_data.formations;
        form_idx = find(data.MD(idx) >= formations.TopMD & ...
            data.MD(idx) < formations.BottomMD, 1, 'first');
        if isempty(form_idx)
            form_idx = height(formations);
        end
        permeable = formations.PermeabilityIndex(form_idx) > 0.5;
    end
end
