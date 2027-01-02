function [cuttings_load, cleaning_efficiency, packoff_index] = ...
    calculate_hole_cleaning(drilling_data, annular_velocity, config)
% CALCULATE_HOLE_CLEANING Calculate annular cuttings load and pack-off index.
%
% Inputs:
%   drilling_data    - struct containing drilling time-series table (.data)
%   annular_velocity - annular fluid velocity [Nx1], m/s
%   config           - configuration struct
%
% Outputs:
%   cuttings_load       - cumulative unremoved cuttings volume in annulus [Nx1], m^3
%   cleaning_efficiency - dimensionless hole-cleaning efficiency [Nx1], in (0, 1]
%   packoff_index       - dimensionless ratio cuttings_load / cuttings_capacity_m3 [Nx1]
%
% Volumetric mass-balance model (all volumes in m^3 per step dt_hours):
%   cuttings_generation = ROP * hole_area * dt_hours
%   transport_capacity  = k_transport * annular_velocity * annular_area * 3600 * ...
%                         cleaning_efficiency * dt_hours
%   cuttings_load(t)    = max(0, cuttings_load(t-1) + cuttings_generation - transport_capacity)
%   packoff_index(t)    = cuttings_load(t) / cuttings_capacity_m3

    data = drilling_data.data;
    n_points = height(data);
    dt_hours = config.simulation.dt_minutes / 60;

    cuttings_load = zeros(n_points, 1);
    cleaning_efficiency = zeros(n_points, 1);
    packoff_index = zeros(n_points, 1);

    % Wellbore and annular cross-sectional areas (m^2)
    hole_diameter = config.geometry.hole_diameter_m;
    pipe_od = config.geometry.pipe_od_m;
    hole_area = (pi / 4) * hole_diameter^2;
    annular_area = (pi / 4) * (hole_diameter^2 - pipe_od^2);

    % Reference operating parameters for efficiency normalization
    flow_ref = config.refs.FlowRate;
    rpm_ref = config.refs.RPM;

    % Cuttings Capacity Threshold in m^3 (separate from dimensionless packoff_index threshold)
    cuttings_capacity_m3 = config.thresholds.cuttings_capacity_m3;

    % Dimensionless cuttings volumetric transport concentration factor (m^3 cuttings / m^3 fluid)
    k_transport = config.physics.k_transport;

    for i = 1:n_points
        % Vertical wellbore approximation (inclination = 0)
        inclination_factor = 0.0;

        % Cleaning efficiency improves with annular circulation and pipe rotation
        if data.FlowRate(i) > 100 && data.RPM(i) > 10
            cleaning_efficiency(i) = min(1.0, ...
                0.4 + 0.3 * (data.FlowRate(i) / flow_ref) + ...
                0.2 * (data.RPM(i) / rpm_ref) - ...
                0.1 * inclination_factor);
        else
            cleaning_efficiency(i) = 0.2; % Reduced cleaning during Connection or static pauses
        end

        % Drilled cuttings volume generated during this step (m^3)
        if data.ROP(i) > 0.1
            cuttings_generation = data.ROP(i) * hole_area * dt_hours;
        else
            cuttings_generation = 0;
        end

        % Cuttings volume removed from the annulus during this step (m^3)
        transport_capacity = k_transport * annular_velocity(i) * annular_area * ...
            3600 * cleaning_efficiency(i) * dt_hours;

        % Update cumulative unremoved cuttings load (m^3)
        if i > 1
            cuttings_load(i) = max(0, ...
                cuttings_load(i-1) + cuttings_generation - transport_capacity);
        else
            cuttings_load(i) = max(0, cuttings_generation - transport_capacity);
        end

        % Dimensionless Pack-off Index (> 1.0 indicates critical cuttings accumulation)
        packoff_index(i) = cuttings_load(i) / cuttings_capacity_m3;
    end

    if is_verbose_logging(config)
        fprintf('    Hole cleaning: mean cuttings_load = %.3f m^3, mean packoff_index = %.3f\n', ...
            mean(cuttings_load), mean(packoff_index));
    end
end
