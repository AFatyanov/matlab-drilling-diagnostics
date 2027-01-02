function [MSE, mse_axial, mse_rotational] = calculate_mse(drilling_data, config, conn_mask)
% CALCULATE_MSE Calculate Mechanical Specific Energy (MSE) using Teale (1965).
%
% Inputs:
%   drilling_data - struct containing drilling time-series table (.data)
%   config        - configuration struct
%   conn_mask     - (optional) logical Connection mask [Nx1], true during Connections
%
% Outputs:
%   MSE            - total Mechanical Specific Energy [Nx1], MPa (NaN outside drilling)
%   mse_axial      - axial work component [Nx1], MPa (NaN outside drilling)
%   mse_rotational - rotational work component [Nx1], MPa (NaN outside drilling)
%
% Teale (1965) equation in SI / MPa:
%   mse_axial      = (WOB * 9806.65) / bit_area / 1e6
%   mse_rotational = (120 * pi * RPM * Torque * 1000) / (bit_area * ROP) / 1e6
%   MSE            = mse_axial + mse_rotational
% where:
%   WOB      - weight on bit (metric tons, 1 t = 9806.65 N)
%   bit_area - cross-sectional bit area (m^2)
%   RPM      - rotary speed (rev/min)
%   Torque   - surface/bit torque (kN*m, 1 kN*m = 1000 N*m)
%   ROP      - rate of penetration (m/h)

    data = drilling_data.data;
    n_points = height(data);

    MSE = NaN(n_points, 1);
    mse_axial = NaN(n_points, 1);
    mse_rotational = NaN(n_points, 1);

    bit_diameter = config.geometry.bit_diameter_m;
    bit_area = (pi / 4) * bit_diameter^2;

    if isfield(config, 'physics') && isfield(config.physics, 'mse_coeff')
        mse_coeff = config.physics.mse_coeff; % 120 * pi
    else
        mse_coeff = 120 * pi;
    end

    % Physical unit conversion constants
    newtons_per_ton = 9806.65;
    newton_meters_per_knm = 1000.0;
    pa_per_mpa = 1e6;

    % Thresholds separating active drilling from Connection / non-drilling states
    rop_safe_threshold = 0.1; % m/h
    wob_safe_threshold = 1.0; % metric tons
    has_conn_mask = (nargin >= 3) && ~isempty(conn_mask) && numel(conn_mask) == n_points;

    for i = 1:n_points
        is_conn = has_conn_mask && logical(conn_mask(i));
        if ~is_conn && data.ROP(i) > rop_safe_threshold && data.WOB(i) > wob_safe_threshold
            axial_pa = (data.WOB(i) * newtons_per_ton) / bit_area;
            rotational_pa = (mse_coeff * data.RPM(i) * data.Torque(i) * newton_meters_per_knm) / ...
                (bit_area * data.ROP(i));

            mse_axial(i) = axial_pa / pa_per_mpa;
            mse_rotational(i) = rotational_pa / pa_per_mpa;
            MSE(i) = mse_axial(i) + mse_rotational(i);
        else
            MSE(i) = NaN;
            mse_axial(i) = NaN;
            mse_rotational(i) = NaN;
        end
    end

    valid_mse = MSE(~isnan(MSE));
    if ~isempty(valid_mse) && is_verbose_logging(config)
        fprintf('    MSE: mean = %.1f, min = %.1f, max = %.1f MPa\n', ...
            mean(valid_mse), min(valid_mse), max(valid_mse));
    end
end
