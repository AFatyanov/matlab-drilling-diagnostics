function features_data = calculate_diagnostic_features(drilling_data, conn_mask, ...
    ECD, cuttings_load, packoff_index, MSE, config)
% CALCULATE_DIAGNOSTIC_FEATURES Compute NaN-safe engineering, physical,
% statistical, and composite diagnostic features from observed drilling data.
%
% Inputs:
%   drilling_data - struct with post-response observed drilling data (.time, .data)
%   conn_mask     - logical vector [Nx1], true during planned Connection intervals
%   ECD           - Equivalent Circulating Density [Nx1], g/cm^3 (recomputed post-response)
%   cuttings_load - cumulative annular Cuttings Load [Nx1], m^3 (recomputed post-response)
%   packoff_index - dimensionless Pack-off Index [Nx1] (recomputed post-response)
%   MSE           - Mechanical Specific Energy [Nx1], MPa (recomputed post-response)
%   config        - configuration struct (defaults to get_default_config())
%
% Output:
%   features_data - struct containing observable diagnostic features and timestamps

    if nargin < 7 || isempty(config)
        config = get_default_config();
    end

    data = drilling_data.data;
    n_points = height(data);
    is_drilling = ~logical(conn_mask(:));

    features_data = struct();
    if isfield(drilling_data, 'time')
        features_data.time = drilling_data.time(:);
    end
    features_data.is_drilling = is_drilling;

    %% Engineering pressure-margin features
    features_data.ecd_vs_pp = ECD(:) - data.PorePressure(:);
    features_data.fg_vs_ecd = data.FractureGradient(:) - ECD(:);
    features_data.mud_window = data.FractureGradient(:) - data.PorePressure(:);
    features_data.critical_pressure = min(features_data.ecd_vs_pp, features_data.fg_vs_ecd);

    %% Physical diagnostic features
    features_data.cuttings_load = cuttings_load(:);
    features_data.packoff_index = packoff_index(:);
    features_data.MSE = MSE(:);
    features_data.ECD = ECD(:);

    window = config.detectors.window;

    %% Rolling statistics - Pit Volume (drilling samples only, NaN-safe)
    features_data.pit_volume_trend = zeros(n_points, 1);
    features_data.pit_volume_rate = zeros(n_points, 1);
    features_data.pit_volume_baseline = zeros(n_points, 1);

    for i = 1:n_points
        if i <= window
            idx = 1:i;
        else
            idx = (i - window):(i - 1);
        end

        baseline_idx = idx(is_drilling(idx));
        valid_vals = data.PitVolume(baseline_idx);
        valid_vals = valid_vals(isfinite(valid_vals));
        if ~isempty(valid_vals)
            baseline = mean(valid_vals, 'omitnan');
            features_data.pit_volume_baseline(i) = baseline;
            if isfinite(data.PitVolume(i))
                features_data.pit_volume_trend(i) = data.PitVolume(i) - baseline;
            end
        end

        if i > 1 && is_drilling(i) && isfinite(data.PitVolume(i)) && isfinite(data.PitVolume(i - 1))
            features_data.pit_volume_rate(i) = data.PitVolume(i) - data.PitVolume(i - 1);
        end
    end

    %% Rolling statistics - Gas (drilling samples only, NaN-safe)
    features_data.gas_rate_change = zeros(n_points, 1);
    features_data.gas_zscore = zeros(n_points, 1);

    for i = (window + 1):n_points
        idx = (i - window):(i - 1);
        baseline_idx = idx(is_drilling(idx));
        valid_vals = data.Gas(baseline_idx);
        valid_vals = valid_vals(isfinite(valid_vals));

        if numel(valid_vals) >= 5 && is_drilling(i) && isfinite(data.Gas(i))
            mu = mean(valid_vals, 'omitnan');
            sigma = std(valid_vals, 'omitnan');

            if isfinite(sigma) && sigma > 0.05
                features_data.gas_zscore(i) = (data.Gas(i) - mu) / sigma;
            end
            if isfinite(data.Gas(i - 1))
                features_data.gas_rate_change(i) = data.Gas(i) - data.Gas(i - 1);
            end
        end
    end

    %% Rolling statistics - SPP (NaN-safe baseline and slope)
    features_data.spp_deviation = zeros(n_points, 1);
    features_data.spp_trend = zeros(n_points, 1);
    features_data.spp_baseline = zeros(n_points, 1);

    for i = (window + 1):n_points
        idx = (i - window):(i - 1);
        baseline_idx = idx(is_drilling(idx));
        raw_vals = data.SPP(baseline_idx);
        valid_mask = isfinite(raw_vals);
        valid_vals = raw_vals(valid_mask);

        if numel(valid_vals) >= 5
            mu = mean(valid_vals, 'omitnan');
            features_data.spp_baseline(i) = mu;
            if isfinite(data.SPP(i))
                features_data.spp_deviation(i) = data.SPP(i) - mu;
            end

            if numel(valid_vals) >= 10
                x = find(valid_mask);
                features_data.spp_trend(i) = safe_linear_slope(x, valid_vals);
            end
        end
    end

    %% Rolling statistics - Torque (NaN-safe)
    features_data.torque_zscore = zeros(n_points, 1);
    features_data.torque_deviation = zeros(n_points, 1);

    for i = (window + 1):n_points
        idx = (i - window):(i - 1);
        baseline_idx = idx(is_drilling(idx));
        valid_vals = data.Torque(baseline_idx);
        valid_vals = valid_vals(isfinite(valid_vals));

        if numel(valid_vals) >= 5 && is_drilling(i) && isfinite(data.Torque(i))
            mu = mean(valid_vals, 'omitnan');
            sigma = std(valid_vals, 'omitnan');

            features_data.torque_deviation(i) = data.Torque(i) - mu;
            if isfinite(sigma) && sigma > 0.1
                features_data.torque_zscore(i) = (data.Torque(i) - mu) / sigma;
            end
        end
    end

    %% Rolling statistics - Hookload (NaN-safe)
    features_data.hookload_zscore = zeros(n_points, 1);
    features_data.hookload_deviation = zeros(n_points, 1);

    for i = (window + 1):n_points
        idx = (i - window):(i - 1);
        baseline_idx = idx(is_drilling(idx));
        valid_vals = data.Hookload(baseline_idx);
        valid_vals = valid_vals(isfinite(valid_vals));

        if numel(valid_vals) >= 5 && is_drilling(i) && isfinite(data.Hookload(i))
            mu = mean(valid_vals, 'omitnan');
            sigma = std(valid_vals, 'omitnan');

            features_data.hookload_deviation(i) = data.Hookload(i) - mu;
            if isfinite(sigma) && sigma > 0.5
                features_data.hookload_zscore(i) = (data.Hookload(i) - mu) / sigma;
            end
        end
    end

    %% Rolling statistics - ROP (NaN-safe)
    features_data.rop_trend = zeros(n_points, 1);
    features_data.rop_normalized = zeros(n_points, 1);

    for i = (window + 1):n_points
        idx = (i - window):(i - 1);
        baseline_idx = idx(is_drilling(idx));
        raw_vals = data.ROP(baseline_idx);
        valid_mask = isfinite(raw_vals);
        valid_vals = raw_vals(valid_mask);

        if numel(valid_vals) >= 5 && is_drilling(i) && isfinite(data.ROP(i))
            mu = mean(valid_vals, 'omitnan');
            if isfinite(mu) && mu > 0
                features_data.rop_normalized(i) = data.ROP(i) / mu;
            end

            x = find(valid_mask);
            features_data.rop_trend(i) = safe_linear_slope(x, valid_vals);
        end
    end

    %% Rolling statistics - Flow Rate (NaN-safe)
    features_data.flow_deviation = zeros(n_points, 1);

    for i = (window + 1):n_points
        idx = (i - window):(i - 1);
        baseline_idx = idx(is_drilling(idx));
        valid_vals = data.FlowRate(baseline_idx);
        valid_vals = valid_vals(isfinite(valid_vals));

        if numel(valid_vals) >= 5 && isfinite(data.FlowRate(i))
            mu = mean(valid_vals, 'omitnan');
            features_data.flow_deviation(i) = data.FlowRate(i) - mu;
        end
    end

    %% Rolling statistics - MSE (NaN-safe)
    features_data.mse_baseline = NaN(n_points, 1);
    features_data.mse_zscore = zeros(n_points, 1);

    for i = (window + 1):n_points
        idx = (i - window):(i - 1);
        baseline_idx = idx(is_drilling(idx));
        valid_vals = MSE(baseline_idx);
        valid_vals = valid_vals(isfinite(valid_vals));

        if numel(valid_vals) >= 5 && is_drilling(i) && isfinite(MSE(i))
            mu = mean(valid_vals, 'omitnan');
            sigma = std(valid_vals, 'omitnan');
            features_data.mse_baseline(i) = mu;
            if isfinite(sigma) && sigma > 1.0
                features_data.mse_zscore(i) = (MSE(i) - mu) / sigma;
            end
        end
    end

    %% Composite diagnostic indices (sign-consistent)
    % Overall hydraulic/mechanical instability index
    features_data.instability_index = abs(features_data.spp_deviation) ./ ...
                                       (features_data.spp_baseline + 1e-6) + ...
                                       abs(features_data.torque_zscore) ./ 5 + ...
                                       abs(features_data.hookload_zscore) ./ 5;

    % Stuck pipe risk index: cuttings load + positive torque and hookload anomalies
    features_data.stuck_risk_index = max(0, features_data.packoff_index) + ...
                                      max(0, features_data.torque_zscore) ./ 3 + ...
                                      max(0, features_data.hookload_zscore) ./ 3;

    % Kick risk index: underbalance (ECD < PP), positive pit gain, positive gas rise
    features_data.kick_risk_index = max(0, -features_data.ecd_vs_pp) * 10 + ...
                                     max(0, features_data.pit_volume_trend) ./ 2 + ...
                                     max(0, features_data.gas_zscore) ./ 5;

    % Loss risk index: overpressure (ECD > FG) and negative pit volume trend (mud loss)
    features_data.loss_risk_index = max(0, -features_data.fg_vs_ecd) * 10 + ...
                                     max(0, -features_data.pit_volume_trend) ./ 2;

    if is_verbose_logging(config)
        fprintf('    Diagnostic features computed: 4 engineering, 4 physical, 15 statistical, 4 composite\n');
    end
end

function slope = safe_linear_slope(x, y)
% Compute linear regression slope on finite samples without polyfit warnings.
    x = double(x(:));
    y = double(y(:));
    valid = isfinite(x) & isfinite(y);
    x = x(valid);
    y = y(valid);

    if numel(x) < 2
        slope = 0.0;
        return;
    end

    xm = x - mean(x);
    denom = sum(xm .^ 2);
    if denom <= eps
        slope = 0.0;
        return;
    end

    ym = y - mean(y);
    slope = sum(xm .* ym) / denom;
end
