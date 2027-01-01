function drilling_data = generate_synthetic_drilling(config, formations)
% GENERATE_SYNTHETIC_DRILLING Generate synthetic drilling time series with physical correlations.
%
% Inputs (optional):
%   config     - configuration struct (defaults to get_default_config())
%   formations - geological formations table (defaults to generate_formation_model())
%
% Output:
%   drilling_data - struct with fields:
%       time: datetime array [Nx1]
%       data: table [Nx15]
%       formations: table - geological formations

    % Load default configuration and formation model when omitted
    if nargin < 1 || isempty(config)
        config = get_default_config();
    end
    if nargin < 2 || isempty(formations)
        formations = generate_formation_model();
    end

    % Seed RNG explicitly from configuration for deterministic generation
    if isfield(config, 'simulation') && isfield(config.simulation, 'random_seed') && ...
            ~isempty(config.simulation.random_seed)
        rng(config.simulation.random_seed, 'twister');
    end
    
    % Simulation parameters
    n_points = config.simulation.n_points;
    dt_minutes = config.simulation.dt_minutes;
    start_time = datetime('2026-06-01 00:00:00');
    time = start_time + minutes((0:n_points-1)' * dt_minutes);
    dt_hours = dt_minutes / 60;
    
    % Preallocate parameter arrays
    MD = zeros(n_points, 1);
    TVD = zeros(n_points, 1);
    ROP = zeros(n_points, 1);
    WOB = zeros(n_points, 1);
    RPM = zeros(n_points, 1);
    Torque = zeros(n_points, 1);
    Hookload = zeros(n_points, 1);
    SPP = zeros(n_points, 1);
    FlowRate = zeros(n_points, 1);
    MudWeight = zeros(n_points, 1);
    ECD = zeros(n_points, 1);
    PitVolume = zeros(n_points, 1);
    Gas = zeros(n_points, 1);
    PorePressure = zeros(n_points, 1);
    FractureGradient = zeros(n_points, 1);
    
    % Autoregressive noise memory coefficient for smooth fluctuations
    noise_memory = 0.7;
    noise_wob = 0; noise_rpm = 0; noise_torque = 0;
    noise_spp = 0; noise_flow = 0; noise_pit = 0; noise_gas = 0;
    
    % Wellbore and bit cross-sectional geometry
    hole_area = pi/4 * config.geometry.hole_diameter_m^2;
    bit_area = pi/4 * config.geometry.bit_diameter_m^2;
    
    % Scenario toggle (Control Scenario runs nominal drilling when false)
    enable_perturbations = true;
    if isfield(config, 'scenario') && isfield(config.scenario, 'enable_perturbations') && ...
            ~isempty(config.scenario.enable_perturbations)
        enable_perturbations = logical(config.scenario.enable_perturbations);
    end

    % Load configurable Scenario Perturbation profiles (active only when enable_perturbations is true)
    overpressure_cfg = get_scenario_profile(config, 'overpressure_zone', struct( ...
        'enabled', true, 'start_hour', 16, 'end_hour', 20, 'pore_pressure_delta', 0.30));
    weak_cfg = get_scenario_profile(config, 'weak_zone', struct( ...
        'enabled', true, 'start_hour', 40, 'end_hour', 44, 'fracture_gradient_delta', -0.56));
    cleaning_cfg = get_scenario_profile(config, 'poor_hole_cleaning', struct( ...
        'enabled', true, 'start_hour', 62, 'end_hour', 69, ...
        'flow_factor', 0.35, 'rpm_factor', 0.70, 'wob_factor', 1.25, ...
        'spp_drag_bar', 80.0, 'torque_drag_knm', 10.0, 'rop_degradation', 0.65));
    sticking_cfg = get_scenario_profile(config, 'sticking_zone', struct( ...
        'enabled', true, 'start_hour', 88, 'end_hour', 91, 'pore_pressure_delta', -0.10));

    pit_base = 50.0;
    if isfield(config, 'refs') && isfield(config.refs, 'PitVolume') && ...
            ~isempty(config.refs.PitVolume)
        pit_base = config.refs.PitVolume;
    end

    % Initial depth
    MD(1) = config.simulation.start_md;
    TVD(1) = MD(1) * 0.95;
    
    % Generate time-series parameters point by point
    for i = 1:n_points
        t_hours = (i-1) * dt_minutes / 60;
        
        % Look up active geological formation at current MD
        active_form = find_formation(formations, MD(i));
        
        % Formation pore pressure and fracture gradients [g/cm^3]
        PorePressure(i) = active_form.PPGradient;
        FractureGradient(i) = active_form.FGGradient;

        % Evaluate active Scenario Perturbation profiles (strictly disabled in Control Scenario)
        in_overpressure = enable_perturbations && is_profile_active(overpressure_cfg, t_hours);
        in_weak_zone = enable_perturbations && is_profile_active(weak_cfg, t_hours);
        in_poor_cleaning = enable_perturbations && is_profile_active(cleaning_cfg, t_hours);
        in_sticking_zone = enable_perturbations && is_profile_active(sticking_cfg, t_hours);

        if in_overpressure
            PorePressure(i) = PorePressure(i) + overpressure_cfg.pore_pressure_delta;
        end
        if in_weak_zone
            FractureGradient(i) = max(PorePressure(i) + 0.02, ...
                FractureGradient(i) + weak_cfg.fracture_gradient_delta);
        end
        if in_sticking_zone
            PorePressure(i) = max(0.95, PorePressure(i) + sticking_cfg.pore_pressure_delta);
        end
        
        % Lithology drillability factor
        lith_factor = active_form.Drillability;
        
        % Binary rig state: Drilling vs planned Connection every 12 hours
        is_connection = mod(t_hours, 12) < 0.5;
        
        if is_connection
            % Planned Connection: drilling stopped and pump flow reduced
            ROP(i) = 0;
            WOB(i) = 0;
            RPM(i) = 0;
            Torque(i) = 2 + rand() * 0.5;
            FlowRate(i) = config.refs.FlowRate * 0.3;
            SPP(i) = 180 * 0.5;
            
            % Depth remains constant during a Connection
            if i > 1
                MD(i) = MD(i-1);
                TVD(i) = TVD(i-1);
            end
        elseif in_sticking_zone
            % Non-connection stationary period with active circulation across permeable zone
            ROP(i) = 0;
            WOB(i) = 0;
            RPM(i) = 0;
            Torque(i) = 2.5 + rand() * 0.5;

            if i > 1
                MD(i) = MD(i-1);
                TVD(i) = TVD(i-1);
            end

            noise_flow = noise_memory * noise_flow + (1 - noise_memory) * randn() * 50;
            FlowRate(i) = config.refs.FlowRate + noise_flow;
            FlowRate(i) = max(1500, min(2100, FlowRate(i)));

            spp_base = 180;
            SPP(i) = spp_base * (FlowRate(i) / config.refs.FlowRate)^1.8 * ...
                     (1 + MD(i) / 10000);
            noise_spp = noise_memory * noise_spp + (1 - noise_memory) * randn() * 5;
            SPP(i) = SPP(i) + noise_spp;
        else
            % Drilling regime: correlated mechanical and hydraulic parameters
            
            % WOB with autoregressive noise
            noise_wob = noise_memory * noise_wob + (1-noise_memory) * randn() * 2;
            WOB(i) = config.refs.WOB + noise_wob;
            WOB(i) = max(8, min(22, WOB(i)));
            
            % RPM with autoregressive noise
            noise_rpm = noise_memory * noise_rpm + (1-noise_memory) * randn() * 8;
            RPM(i) = config.refs.RPM + noise_rpm;
            RPM(i) = max(80, min(150, RPM(i)));

            if in_poor_cleaning
                WOB(i) = max(5, min(30, WOB(i) * cleaning_cfg.wob_factor));
                RPM(i) = max(15, RPM(i) * cleaning_cfg.rpm_factor);
            end
            
            % ROP: formation-aware drilling rate model
            wob_term = (WOB(i) / config.refs.WOB)^0.8;
            rpm_term = (RPM(i) / config.refs.RPM)^0.6;
            formation_term = lith_factor;
            hydraulic_term = 1.0;  % nominal hydraulic efficiency factor
            dp_term = 1.0;         % nominal differential-pressure factor
            wear_term = 1.0;       % nominal bit-wear factor
            
            ROP(i) = config.refs.ROP * wob_term * rpm_term * formation_term * ...
                     hydraulic_term * dp_term * wear_term;
            if in_poor_cleaning
                cleaning_phase = (t_hours - cleaning_cfg.start_hour) / ...
                    max(eps, cleaning_cfg.end_hour - cleaning_cfg.start_hour);
                drag_phase = max(0, (cleaning_phase - 0.4) / 0.6);
                ROP(i) = max(0.5, min(40, ROP(i) * (1 - cleaning_cfg.rop_degradation * drag_phase)));
            else
                ROP(i) = max(5, min(40, ROP(i)));
            end
            
            % Depth advances only while drilling
            if i > 1
                MD(i) = MD(i-1) + ROP(i) * dt_hours;
                TVD(i) = MD(i) * 0.95;
            end
            
            % Torque: function of WOB, RPM, and formation abrasiveness
            base_torque = 12;
            torque = base_torque * ...
                     (WOB(i) / config.refs.WOB)^0.9 * ...
                     (RPM(i) / config.refs.RPM)^0.4 * ...
                     (1 + active_form.Abrasiveness * 0.2);
            noise_torque = noise_memory * noise_torque + (1-noise_memory) * randn() * 1.5;
            if in_poor_cleaning
                Torque(i) = max(6, torque + noise_torque + cleaning_cfg.torque_drag_knm * drag_phase);
            else
                Torque(i) = max(6, min(20, torque + noise_torque));
            end
            
            % FlowRate with autoregressive noise
            noise_flow = noise_memory * noise_flow + (1-noise_memory) * randn() * 50;
            FlowRate(i) = config.refs.FlowRate + noise_flow;
            if in_poor_cleaning
                FlowRate(i) = max(200, FlowRate(i) * cleaning_cfg.flow_factor);
            else
                FlowRate(i) = max(1500, min(2100, FlowRate(i)));
            end
            
            % SPP: function of FlowRate and measured depth
            spp_base = 180;
            SPP(i) = spp_base * (FlowRate(i)/config.refs.FlowRate)^1.8 * ...
                     (1 + MD(i)/10000);
            noise_spp = noise_memory * noise_spp + (1-noise_memory) * randn() * 5;
            SPP(i) = SPP(i) + noise_spp;
            if in_poor_cleaning
                SPP(i) = SPP(i) + cleaning_cfg.spp_drag_bar * drag_phase;
            end
        end
        
        % Mud Weight with slow depth trend (computed before Hookload so i=1 uses valid buoyancy)
        MudWeight(i) = config.fluid.mud_weight_base + MD(i)/5000 * 0.05 + randn() * 0.008;

        % Hookload: buoyant drillstring weight minus WOB during drilling
        string_weight = config.physics.base_bha_weight + MD(i) * config.physics.pipe_weight_per_m;
        buoyancy = 1 - MudWeight(i) / config.physics.steel_density_equiv;
        if is_connection
            Hookload(i) = string_weight * buoyancy * (1.0 + rand() * 0.05);
        elseif in_sticking_zone
            Hookload(i) = string_weight * buoyancy + randn() * 1.5;
        else
            Hookload(i) = string_weight * buoyancy - WOB(i) + randn() * 1.5;
        end
        
        % ECD: initial approximation (refined in calculate_hydraulics)
        annular_pressure_equiv = SPP(i) / 200 * 0.05;
        ECD(i) = MudWeight(i) + annular_pressure_equiv;
        
        % Pit Volume: stationary mean-reverting AR(1) baseline noise around base volume
        if i == 1
            PitVolume(i) = pit_base;
        else
            noise_pit = noise_memory * noise_pit + (1 - noise_memory) * randn() * 0.15;
            PitVolume(i) = pit_base + noise_pit;
        end
        
        % Gas: baseline level plus formation gas potential
        noise_gas = noise_memory * noise_gas + (1-noise_memory) * randn() * 0.2;
        Gas(i) = 0.5 + active_form.GasPotential * 0.5 + rand() * 0.3 + noise_gas;
        Gas(i) = max(0.1, Gas(i));
    end
    
    % Assemble output struct
    drilling_data = struct();
    drilling_data.time = time;
    drilling_data.data = table(MD, TVD, ROP, WOB, RPM, Torque, Hookload, ...
                               SPP, FlowRate, MudWeight, ECD, PitVolume, ...
                               Gas, PorePressure, FractureGradient);
    drilling_data.formations = formations;
    drilling_data.scenario = struct('enable_perturbations', enable_perturbations);
    drilling_data.complications_ground_truth = table();
    
    fprintf('    Synthetic data: MD %.1f to %.1f m\n', min(MD), max(MD));
    fprintf('    Mean drilling ROP: %.1f m/h\n', mean(ROP(ROP > 0)));
end

function form = find_formation(formations, md)
% Find active geological formation for a given measured depth (MD)
    idx = find(md >= formations.TopMD & md < formations.BottomMD, 1);
    if isempty(idx)
        idx = height(formations);
    end
    form = formations(idx, :);
end

function profile = get_scenario_profile(config, field_name, defaults)
% Merge user-configured Scenario Perturbation profile fields over defaults
    profile = defaults;
    if isfield(config, 'scenario') && isfield(config.scenario, field_name) && ...
            isstruct(config.scenario.(field_name))
        user_profile = config.scenario.(field_name);
        names = fieldnames(user_profile);
        for k = 1:numel(names)
            profile.(names{k}) = user_profile.(names{k});
        end
    end
end

function active = is_profile_active(profile, t_hours)
% Check whether a Scenario Perturbation profile is enabled and active at t_hours
    active = isfield(profile, 'enabled') && logical(profile.enabled) && ...
        t_hours >= profile.start_hour && t_hours <= profile.end_hour;
end
