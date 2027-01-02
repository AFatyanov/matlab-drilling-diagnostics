function drilling_data = apply_sensor_response(drilling_data, complications, ...
    ECD, cuttings_load, packoff_index, MSE, conn_mask, config) %#ok<INUSD>
% APPLY_SENSOR_RESPONSE Apply physically consistent surface sensor responses
% for triggered downhole complications.
%
% Inputs:
%   drilling_data - struct with synthetic drilling time series (.time, .data)
%   complications - table of triggered Complication records
%   ECD           - Equivalent Circulating Density [Nx1], g/cm^3
%   cuttings_load - cumulative annular cuttings load [Nx1], m^3
%   packoff_index - dimensionless Pack-off Index [Nx1]
%   MSE           - Mechanical Specific Energy [Nx1], MPa
%   conn_mask     - logical Connection mask [Nx1]
%   config        - configuration struct
%
% Output:
%   drilling_data - updated struct with observed sensor responses in .data
%
% Physical sensor responses (without adding new data channels):
%   kick:               PitVolume rises, Gas rises, MudWeight dilutes, SPP drops
%   losses:             PitVolume drops, SPP drops, pump input FlowRate unchanged
%   packoff:            SPP rises, Torque rises, ROP drops, FlowRate may drop slightly
%   stuck_mechanical /
%   stuck_differential: ROP drops to 0, Hookload and Torque increase physically

    data = drilling_data.data;
    n_points = height(data);
    dt_hours = config.simulation.dt_minutes / 60;

    k_influx = config.physics.k_influx;
    k_loss = config.physics.k_loss;

    for c = 1:height(complications)
        comp = complications(c, :);

        start_idx = find(drilling_data.time >= comp.start_time, 1, 'first');
        end_idx = find(drilling_data.time <= comp.end_time, 1, 'last');

        if isempty(start_idx) || isempty(end_idx)
            continue;
        end

        end_idx = min(end_idx, n_points);
        n_steps = max(1, end_idx - start_idx + 1);
        cum_influx = 0;
        cum_loss = 0;

        for i = start_idx:end_idx
            if conn_mask(i)
                continue;
            end

            % Smooth normalized progression across the complication interval in (0, 1]
            progress = (i - start_idx + 1) / n_steps;

            switch comp.type{1}
                case 'kick'
                    % Formation fluid influx: pit gain, gas rise, mud dilution, SPP drop
                    kick_drawdown = max(0, data.PorePressure(i) - ECD(i));
                    if kick_drawdown > 0
                        step_influx = k_influx * (kick_drawdown / 0.10)^1.2 * dt_hours;
                        cum_influx = cum_influx + step_influx;
                    end

                    if cum_influx > 0
                        data.PitVolume(i) = data.PitVolume(i) + cum_influx;
                        data.Gas(i) = data.Gas(i) + cum_influx * 1.5;

                        mw_dilution = min(0.25, cum_influx * 0.02);
                        data.MudWeight(i) = max(0.85, data.MudWeight(i) - mw_dilution);

                        % Lighter influx fluid reduces annular hydrostatic head -> SPP drops
                        spp_drop = cum_influx * 6.0;
                        data.SPP(i) = max(10.0, data.SPP(i) - spp_drop);
                    end

                case 'losses'
                    % Mud losses to formation: pit drop and SPP drop; pump input FlowRate unchanged
                    loss_overpressure = max(0, ECD(i) - data.FractureGradient(i));
                    if loss_overpressure > 0
                        step_loss = k_loss * (loss_overpressure / 0.10)^1.2 * dt_hours;
                        cum_loss = cum_loss + step_loss;
                    end

                    if cum_loss > 0
                        data.PitVolume(i) = max(0.0, data.PitVolume(i) - cum_loss);
                        data.SPP(i) = max(10.0, data.SPP(i) - cum_loss * 6.0);
                    end

                case 'packoff'
                    % Annular cuttings pack-off: SPP and Torque rise, ROP drops, slight FlowRate restriction
                    packoff_severity = min(2.0, max(0.2, packoff_index(i))) * progress;

                    data.SPP(i) = data.SPP(i) + packoff_severity * 35.0;
                    data.Torque(i) = data.Torque(i) * (1 + packoff_severity * 0.45);
                    data.ROP(i) = data.ROP(i) * max(0.15, 1 - packoff_severity * 0.65);
                    data.FlowRate(i) = data.FlowRate(i) * max(0.85, 1 - packoff_severity * 0.12);

                case 'stuck_mechanical'
                    % Mechanical sticking: ROP drops to 0, high overpull Hookload, Torque, and SPP
                    data.ROP(i) = 0;
                    data.Torque(i) = max(data.Torque(i), 10.0) * (1 + progress * 1.2);
                    data.Hookload(i) = data.Hookload(i) + progress * 15.0;
                    data.SPP(i) = data.SPP(i) + progress * 20.0;

                case 'stuck_differential'
                    % Differential sticking: ROP drops to 0, overbalance-driven Hookload and Torque rise
                    data.ROP(i) = 0;
                    overbalance = max(0.05, ECD(i) - data.PorePressure(i));
                    stick_force = overbalance * 60.0 * progress;
                    data.Hookload(i) = data.Hookload(i) + stick_force;
                    data.Torque(i) = max(data.Torque(i), 8.0) * (1 + progress * 0.8);
            end
        end
    end

    drilling_data.data = data;

    if is_verbose_logging(config)
        fprintf('    Applied sensor response for %d complications\n', height(complications));
    end
end
