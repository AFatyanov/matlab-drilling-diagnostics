function config = get_default_config()
% GET_DEFAULT_CONFIG Возвращает структуру конфигурации по умолчанию
%
% Выход:
%   config - структура с параметрами симуляции и диагностики

    % Симуляция
    config.simulation.n_points = 480;
    config.simulation.dt_minutes = 15;
    config.simulation.start_md = 2000;
    config.simulation.random_seed = 42;
    
    % Геометрия скважины
    config.geometry.bit_diameter_m = 0.2159;      % 8.5"
    config.geometry.hole_diameter_m = 0.2159;     % 8.5"
    config.geometry.pipe_od_m = 0.127;            % 5"
    config.geometry.pipe_id_m = 0.108;            % 4.25"
    
    % Свойства бурового раствора
    config.fluid.mud_weight_base = 1.15;          % г/см³
    config.fluid.pv = 25;                         % cP
    config.fluid.yp = 12;                         % lb/100ft²
    config.fluid.rheology_factor = 1.0;
    
    % Базовые параметры бурения
    config.refs.WOB = 15;                         % тонн
    config.refs.RPM = 120;
    config.refs.FlowRate = 1800;                  % л/мин
    config.refs.ROP = 25;                         % м/ч
    config.refs.HSI = 2.0;                        % HP/in²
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
    
    % Пороговые значения осложнений
    config.thresholds.kick_margin = 0.03;         % г/см³
    config.thresholds.loss_margin = 0.03;         % г/см³
    config.thresholds.cuttings_capacity_m3 = 1.5; % Cuttings Capacity Threshold [m^3]
    config.thresholds.packoff_index = 1.0;        % dimensionless Pack-off Index threshold
    config.thresholds.stuck_index = 1.0;
    config.thresholds.diff_stick_margin = 0.15;   % г/см³
    
    % Детекторы
    config.detectors.window = 20;
    config.detectors.min_event_points = 4;
    
    % Константы для физики
    config.physics.steel_density_equiv = 7.85;    % г/см³
    config.physics.pipe_weight_per_m = 0.025;     % тонн/м
    config.physics.base_bha_weight = 10;          % тонн
    config.physics.k_hyd = 0.005;                 % annular friction coefficient [bar / (m * (m/s)^1.8)]
    config.physics.k_cuttings = 0.002;            % cuttings pressure loss coefficient [bar / (m^3 * m)]
    config.physics.rho_scale = 0.0980665;         % hydrostatic pressure gradient [bar / ((g/cm^3) * m)]
    config.physics.k_transport = 0.015;           % dimensionless cuttings transport concentration factor
    config.physics.mse_coeff = 120 * pi;          % для MSE
    config.physics.k_influx = 2.5;                % коэффициент притока
    config.physics.k_loss = 3.0;                  % коэффициент поглощения
    
    % Веса для risk score
    config.risk.weights = [0.25, 0.40, 0.20, 0.15];
    config.risk.thresholds = [40, 65, 80];        % low/medium/high/critical
end
