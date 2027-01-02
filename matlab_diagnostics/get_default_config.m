function config = get_default_config()
% GET_DEFAULT_CONFIG Return default configuration struct for simulation and diagnostics.
%
% Output:
%   config - struct containing simulation, geometry, fluid, reference,
%            scenario perturbation, trigger threshold, detector, physics,
%            risk scoring, and post-diagnosis evaluation parameters.

    % Simulation settings
    config.simulation.n_points = 480;
    config.simulation.dt_minutes = 15;
    config.simulation.start_md = 2000;
    config.simulation.random_seed = 42;

    % Wellbore and drillstring geometry
    config.geometry.bit_diameter_m = 0.2159;      % 8.5 in
    config.geometry.hole_diameter_m = 0.2159;     % 8.5 in
    config.geometry.pipe_od_m = 0.127;            % 5.0 in
    config.geometry.pipe_id_m = 0.108;            % 4.25 in

    % Drilling fluid properties
    config.fluid.mud_weight_base = 1.15;          % g/cm^3
    config.fluid.pv = 25;                         % cP
    config.fluid.yp = 12;                         % lb/100ft^2
    config.fluid.rheology_factor = 1.0;

    % Nominal reference drilling parameters
    config.refs.WOB = 15;                         % metric tons
    config.refs.RPM = 120;                        % rev/min
    config.refs.FlowRate = 1800;                  % L/min
    config.refs.ROP = 25;                         % m/h
    config.refs.HSI = 2.0;                        % HP/in^2
    config.refs.PitVolume = 50;                   % base pit volume [m^3]

    % Scenario perturbations (Control Scenario runs with zero perturbations when false)
    config.scenario.enable_perturbations = true;

    % 1. Overpressured formation zone (elevated PorePressure -> kick)
    config.scenario.overpressure_zone = struct( ...
        'enabled', true, ...
        'start_hour', 16, ...
        'end_hour', 20, ...
        'pore_pressure_delta', 0.30);             % g/cm^3

    % 2. Weak / depleted fracture-gradient zone (lowered FractureGradient -> losses)
    config.scenario.weak_zone = struct( ...
        'enabled', true, ...
        'start_hour', 40, ...
        'end_hour', 44, ...
        'fracture_gradient_delta', -0.56);        % g/cm^3

    % 3. Degraded hole cleaning interval (reduced FlowRate/RPM + cuttings-bed drag -> packoff)
    config.scenario.poor_hole_cleaning = struct( ...
        'enabled', true, ...
        'start_hour', 62, ...
        'end_hour', 69, ...
        'flow_factor', 0.35, ...
        'rpm_factor', 0.70, ...
        'wob_factor', 1.25, ...
        'spp_drag_bar', 80.0, ...
        'torque_drag_knm', 10.0, ...
        'rop_degradation', 0.65);

    % 4. Non-connection stationary period in high-overbalance permeable zone (differential stuck)
    config.scenario.sticking_zone = struct( ...
        'enabled', true, ...
        'start_hour', 88, ...
        'end_hour', 91, ...
        'pore_pressure_delta', -0.10);            % g/cm^3 (increases overbalance ECD - PP)

    % Physical Complication trigger thresholds
    config.thresholds.kick_margin = 0.03;         % g/cm^3
    config.thresholds.loss_margin = 0.03;         % g/cm^3
    config.thresholds.cuttings_capacity_m3 = 1.5; % Cuttings Capacity Threshold [m^3]
    config.thresholds.packoff_index = 1.0;        % dimensionless Pack-off Index threshold
    config.thresholds.stuck_index = 1.0;
    config.thresholds.diff_stick_margin = 0.15;   % g/cm^3

    % Complication trigger persistence, cooldown, and secondary thresholds
    config.triggers = struct( ...
        'window', 8, ...                          % persistence check window [samples]
        'cooldown_min', 30, ...                   % cooldown to extend active complication [min]
        'packoff_spp_trend', 5.0, ...             % bar SPP rise across trend window
        'packoff_torque_trend', 0.5, ...          % kN*m Torque rise across trend window
        'packoff_rop_trend', -2.0, ...            % m/h ROP drop across trend window
        'stuck_mech_packoff_index', 1.2, ...      % dimensionless Pack-off Index for mechanical stuck
        'stuck_mech_torque_min', 18.0, ...        % kN*m minimum Torque for mechanical stuck
        'stuck_mech_rop_max', 5.0, ...            % m/h maximum ROP for mechanical stuck
        'stuck_diff_rop_max', 0.5, ...            % m/h maximum ROP for differential stuck
        'stuck_diff_rpm_max', 5.0, ...            % rev/min maximum RPM for differential stuck
        'permeable_gas_min', 1.5, ...             % % Gas threshold indicating permeable zone
        'permeable_index_min', 0.5);              % dimensionless formation PermeabilityIndex threshold

    % Planned pipe Connection detection thresholds
    config.connections = struct( ...
        'flow_fraction', 0.6, ...                 % fraction of max FlowRate for reduced pump flow
        'rop_max', 0.5, ...                       % m/h maximum ROP during Connection
        'wob_max', 1.0, ...                       % metric tons maximum WOB during Connection
        'rpm_max', 5.0, ...                       % rev/min maximum RPM during Connection
        'leading_rpm_ratio', 0.5, ...             % leading-edge RPM ramp-down ratio
        'trailing_rop_max', 5.0, ...              % m/h trailing-edge ROP recovery threshold
        'min_gap', 4);                            % maximum sample gap to merge Connection intervals

    % Offline/batch detector settings (ADR-0003)
    config.detectors.window = 20;
    config.detectors.min_event_points = 4;
    config.detectors.max_gap_points = 1;

    % Level 1 detector thresholds (heuristic rules on observed drilling signals)
    config.detectors.level1 = struct( ...
        'warmup_points', 20, ...
        'kick_pit_trend', 2.0, ...                % m^3 positive pit gain
        'kick_gas', 3.0, ...                      % % gas reading
        'kick_spp_deviation', -10.0, ...          % bar (SPP drop during influx)
        'loss_pit_trend', -2.0, ...               % m^3 negative pit drop
        'loss_spp_deviation', -15.0, ...          % bar (SPP drop during losses)
        'packoff_spp_deviation', 25.0, ...        % bar (SPP rise during pack-off)
        'packoff_torque_zscore', 2.0, ...         % z-score
        'packoff_rop_max', 12.0, ...              % m/h (reduced ROP while drilling)
        'stuck_rop_max', 0.5, ...                 % m/h (stationary outside Connection)
        'stuck_hookload_zscore', 1.5, ...         % z-score
        'stuck_hookload_deviation', 8.0, ...      % metric tons overpull
        'stuck_min_points', 4);

    % Level 2 detector thresholds (engineering pressure margins and hole cleaning)
    config.detectors.level2 = struct( ...
        'warmup_points', 20, ...
        'kick_ecd_margin', 0.05, ...              % g/cm^3 (ECD - PP < margin)
        'kick_gas', 3.0, ...                      % % gas reading
        'kick_pit_trend', 1.5, ...                % m^3 positive pit gain
        'loss_fg_margin', 0.05, ...               % g/cm^3 (FG - ECD < margin)
        'loss_pit_trend', -1.5, ...               % m^3 negative pit drop
        'packoff_index', 0.90, ...                % dimensionless Pack-off Index
        'packoff_spp_trend', 0.5, ...             % bar/step
        'packoff_torque_zscore', 1.5, ...         % z-score
        'packoff_rop_max', 15.0, ...              % m/h
        'stuck_index', 1.0, ...                   % stuck_risk_index threshold
        'stuck_packoff_index', 1.0, ...           % mechanical sticking Pack-off Index
        'stuck_rop_mech_max', 5.0, ...            % m/h for mechanical sticking
        'stuck_rop_diff_max', 0.5, ...            % m/h for differential sticking
        'stuck_hookload_deviation', 8.0, ...      % metric tons overpull
        'stuck_min_points', 4);

    % Level 3 detector thresholds (statistical multi-signal voting)
    config.detectors.level3 = struct( ...
        'warmup_points', 20, ...
        'kick_pit_trend', 1.0, ...                % m^3
        'kick_gas_zscore', 2.0, ...               % z-score
        'kick_spp_deviation', -10.0, ...          % bar (SPP drop during influx)
        'kick_ecd_margin', 0.05, ...              % g/cm^3
        'kick_min_votes', 3, ...
        'loss_pit_rate', -0.3, ...                % m^3/step
        'loss_spp_deviation', -15.0, ...          % bar
        'loss_fg_margin', 0.05, ...               % g/cm^3
        'loss_min_votes', 2, ...
        'packoff_index', 0.80, ...                % dimensionless
        'packoff_spp_trend', 0.3, ...             % bar/step
        'packoff_torque_zscore', 1.5, ...         % z-score
        'packoff_rop_trend', -0.4, ...            % (m/h)/step
        'packoff_mse_rise', 0.20, ...             % fractional MSE increase vs baseline
        'packoff_mse_window', 10, ...             % samples for local MSE baseline
        'packoff_min_votes', 4, ...
        'stuck_hookload_zscore', 1.5, ...         % z-score
        'stuck_hookload_deviation', 8.0, ...      % metric tons
        'stuck_torque_zscore', 1.5, ...           % z-score
        'stuck_rop_max', 0.5, ...                 % m/h
        'stuck_rop_trend', -0.5, ...              % (m/h)/step
        'stuck_index', 0.8, ...                   % stuck_risk_index threshold
        'stuck_min_votes', 3, ...
        'stuck_min_points', 4);

    % Physical model constants
    config.physics.steel_density_equiv = 7.85;    % g/cm^3
    config.physics.pipe_weight_per_m = 0.025;     % metric tons/m
    config.physics.base_bha_weight = 10;          % metric tons
    config.physics.k_hyd = 0.005;                 % annular friction coefficient [bar / (m * (m/s)^1.8)]
    config.physics.k_cuttings = 0.002;            % cuttings pressure loss coefficient [bar / (m^3 * m)]
    config.physics.rho_scale = 0.0980665;         % hydrostatic pressure gradient [bar / ((g/cm^3) * m)]
    config.physics.k_transport = 0.015;           % dimensionless cuttings transport concentration factor
    config.physics.mse_coeff = 120 * pi;          % Teale (1965) rotational MSE constant
    config.physics.k_influx = 2.5;                % kick influx rate coefficient
    config.physics.k_loss = 3.0;                  % mud loss rate coefficient

    % Risk Score weights [L1, L2, L3, Severity] and classification thresholds
    config.risk.weights = [0.25, 0.40, 0.20, 0.15];
    config.risk.thresholds = [40, 65, 80];        % low / medium / high / critical
    config.risk.confidence_thresholds = [0.60, 0.75]; % low / medium / high

    % Post-diagnosis evaluation parameters (ADR-0001)
    config.evaluation.tolerance_steps = 2;        % +-2 steps (+-30 min at 15-min sampling)
    config.evaluation.canonical_types = {'kick', 'losses', 'packoff', 'stuck'};
end
