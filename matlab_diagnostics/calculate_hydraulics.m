function [ECD, annular_velocity, pressure_loss_annulus, cuttings_pressure_loss] = ...
    calculate_hydraulics(drilling_data, cuttings_load, config)
% CALCULATE_HYDRAULICS Calculate annular hydraulics, pressure losses, and ECD.
%
% Inputs:
%   drilling_data - struct containing drilling time-series table (.data)
%   cuttings_load - cumulative annular cuttings volume [Nx1], m^3
%   config        - configuration struct
%
% Outputs:
%   ECD                    - Equivalent Circulating Density [Nx1], g/cm^3
%   annular_velocity       - annular fluid velocity [Nx1], m/s
%   pressure_loss_annulus  - annular friction pressure loss [Nx1], bar
%   cuttings_pressure_loss - additional pressure loss from suspended cuttings [Nx1], bar
%
% Physical model:
%   Annular friction and cuttings pressure losses act along measured depth (MD),
%   while hydrostatic conversion to ECD uses true vertical depth (TVD):
%     dP_ann      = k_hyd * rheology_factor * (Q^1.8 / A_ann^1.8) * MD
%     dP_cuttings = k_cuttings * cuttings_load * MD
%     ECD         = MudWeight + (dP_ann + dP_cuttings) / (rho_scale * TVD)

    data = drilling_data.data;
    n_points = height(data);

    ECD = zeros(n_points, 1);
    annular_velocity = zeros(n_points, 1);
    pressure_loss_annulus = zeros(n_points, 1);
    cuttings_pressure_loss = zeros(n_points, 1);

    % Annular cross-sectional area (m^2)
    hole_diameter = config.geometry.hole_diameter_m;
    pipe_od = config.geometry.pipe_od_m;
    annular_area = (pi / 4) * (hole_diameter^2 - pipe_od^2);

    % Configured hydraulic, rheology, and hydrostatic conversion parameters
    k_hyd = config.physics.k_hyd;
    k_cuttings = config.physics.k_cuttings;
    rheology_factor = config.fluid.rheology_factor;
    rho_scale = config.physics.rho_scale; % bar / ((g/cm^3) * m)

    for i = 1:n_points
        % Convert volumetric flow rate from L/min to m^3/s
        flow_m3s = data.FlowRate(i) / 1000 / 60;
        annular_velocity(i) = flow_m3s / annular_area;

        md = data.MD(i);
        tvd = data.TVD(i);

        % Annular friction loss along measured depth (active circulation only)
        if data.FlowRate(i) > 100 && md > 0
            pressure_loss_annulus(i) = k_hyd * rheology_factor * ...
                (flow_m3s^1.8 / annular_area^1.8) * md;
        end

        % Additional pressure loss due to suspended cuttings along measured depth
        if cuttings_load(i) > 0 && md > 0
            cuttings_pressure_loss(i) = k_cuttings * cuttings_load(i) * md;
        end

        % Convert total circulating pressure loss to ECD using TVD
        if tvd > 0 && data.FlowRate(i) > 100
            total_pressure_loss = pressure_loss_annulus(i) + cuttings_pressure_loss(i);
            ECD(i) = data.MudWeight(i) + total_pressure_loss / (rho_scale * tvd);
        else
            ECD(i) = data.MudWeight(i);
        end
    end

    if is_verbose_logging(config)
        fprintf('    Hydraulics: mean AV = %.2f m/s, mean ECD = %.3f g/cm^3\n', ...
            mean(annular_velocity), mean(ECD));
    end
end
