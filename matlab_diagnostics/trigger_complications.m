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
%   Stuck (mechanical):   packoff_index > stuck_mech_packoff_index + high Torque + sustained low ROP
%   Stuck (differential): ECD - PorePressure > diff_stick_margin + sustained stationary + permeable

    if nargin < 7 || isempty(config)
        config = get_default_config();
    end

    data = drilling_data.data;
    n_points = height(data);

    % Trigger thresholds from configuration
    kick_margin = config.thresholds.kick_margin;
    loss_margin = config.thresholds.loss_margin;
    packoff_threshold = config.thresholds.packoff_index;
    diff_stick_margin = config.thresholds.diff_stick_margin;
    min_duration = config.detectors.min_event_points;

    % Secondary trigger parameters with backward-compatible safe defaults
    trig = resolve_trigger_params(config);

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
    window = trig.window;
    start_idx = max(window, 9);
    if n_points < start_idx
        if is_verbose_logging(config)
            fprintf('    Triggered complications: 0\n');
        end
        return;
    end

    cooldown_min = trig.cooldown_min;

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

            if spp_trend > trig.packoff_spp_trend && ...
                    torque_trend > trig.packoff_torque_trend && ...
                    rop_trend < trig.packoff_rop_trend
                severity = min(100, packoff_index(i) * 50);
                end_idx = min(n_points, i + 8);
                complications = record_complication(complications, ...
                    drilling_data.time(i), drilling_data.time(end_idx), ...
                    data.MD(i), 'packoff', 'cuttings_bed', severity, cooldown_min);
            end
        end

        % === STUCK (mechanical): elevated Pack-off Index + high Torque + sustained low ROP ===
        if packoff_index(i) > trig.stuck_mech_packoff_index && ...
                data.Torque(i) > trig.stuck_mech_torque_min && ...
                data.ROP(i) < trig.stuck_mech_rop_max
            rop_low_count = 0;
            for j = (i - window + 1):i
                if ~conn_mask(j) && data.ROP(j) < trig.stuck_mech_rop_max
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
        stationary = data.ROP(i) < trig.stuck_diff_rop_max && data.RPM(i) < trig.stuck_diff_rpm_max;
        permeable = is_permeable_zone(drilling_data, data, i, trig);

        if overbalance > diff_stick_margin && stationary && permeable
            stationary_count = 0;
            for j = (i - window + 1):i
                if ~conn_mask(j) && ...
                        data.ROP(j) < trig.stuck_diff_rop_max && ...
                        data.RPM(j) < trig.stuck_diff_rpm_max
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

    if is_verbose_logging(config)
        fprintf('    Triggered complications: %d\n', height(complications));
    end
end

function trig = resolve_trigger_params(config)
    defaults = get_default_config();
    trig = defaults.triggers;
    if isfield(config, 'triggers') && isstruct(config.triggers)
        fields = fieldnames(trig);
        for k = 1:numel(fields)
            f = fields{k};
            if isfield(config.triggers, f) && ~isempty(config.triggers.(f))
                trig.(f) = config.triggers.(f);
            end
        end
    end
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

function permeable = is_permeable_zone(drilling_data, data, idx, trig)
    permeable = data.Gas(idx) > trig.permeable_gas_min;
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
        permeable = formations.PermeabilityIndex(form_idx) > trig.permeable_index_min;
    end
end
