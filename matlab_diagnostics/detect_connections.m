function [conn_mask, conn_table] = detect_connections(drilling_data, config)
% DETECT_CONNECTIONS Identify planned pipe Connection intervals.
%
% Inputs:
%   drilling_data - struct containing time vector and drilling parameter table
%   config        - optional configuration struct (defaults to get_default_config())
%
% Outputs:
%   conn_mask  - logical vector [Nx1], true during a planned pipe Connection
%   conn_table - table summarizing contiguous Connection intervals
%
% Method:
%   Combines stopped drilling/rotation (low ROP, WOB, RPM) with reduced pump
%   flow rate so non-connection stationary or stuck-pipe regimes are not
%   falsely masked, expands transitions on both edges, and merges intervals
%   separated by gaps at or below config.connections.min_gap samples.

if nargin < 2 || isempty(config)
    config = get_default_config();
end

p = resolve_connection_params(config);

data = drilling_data.data;
n = height(data);

%% Primary mask for planned pipe Connections
% Planned Connection combines stopped drilling/rotation with reduced pump flow,
% avoiding false masking of non-connection stationary or stuck-pipe regimes.
flow_ref = max(data.FlowRate);
if flow_ref > 0
    is_low_flow = data.FlowRate < (p.flow_fraction * flow_ref);
else
    is_low_flow = true(n, 1);
end
conn_mask = (data.ROP <= p.rop_max) & (data.WOB <= p.wob_max) & ...
    (data.RPM <= p.rpm_max) & is_low_flow;

%% Mask expansion: capture connection ramp-down and ramp-up transitions
% During a pipe Connection, WOB is picked up off bottom, rotation and pumps
% ramp down, a stand is added, and parameters ramp back up. Expand both edges.

% Leading edge transition (WOB picked up, RPM ramping down)
for i = 2:n
    if conn_mask(i) && ~conn_mask(i-1)
        if data.RPM(i-1) < data.RPM(max(1, i-3)) * p.leading_rpm_ratio
            conn_mask(max(1, i-2):i) = true;
        end
    end
end

% Trailing edge transition (drilling parameters recovering)
for i = 1:n-1
    if conn_mask(i) && ~conn_mask(i+1)
        if data.ROP(min(n, i+2)) < p.trailing_rop_max
            conn_mask(i:min(n, i+2)) = true;
        end
    end
end

%% Merge contiguous intervals
% Merge nearby Connection segments separated by <= min_gap samples
min_gap = p.min_gap;
transitions = diff([false; conn_mask; false]);
starts = find(transitions == 1);
ends = find(transitions == -1) - 1;

if isempty(starts)
    conn_table = table();
    return;
end

% Merge closely spaced intervals
merged_starts = starts(1);
merged_ends = [];
for i = 2:length(starts)
    if starts(i) - ends(i-1) <= min_gap
        continue;
    else
        merged_ends(end+1) = ends(i-1); %#ok<AGROW>
        merged_starts(end+1) = starts(i); %#ok<AGROW>
    end
end
merged_ends(end+1) = ends(end);

%% Build Connection interval summary table
if n >= 2
    dt_minutes = minutes(median(diff(drilling_data.time)));
elseif isfield(config, 'simulation') && isfield(config.simulation, 'dt_minutes') && ...
        ~isempty(config.simulation.dt_minutes)
    dt_minutes = config.simulation.dt_minutes;
else
    dt_minutes = 15;
end
n_conn = length(merged_starts);
conn_table = table();
conn_table.start_idx = merged_starts(:);
conn_table.end_idx = merged_ends(:);
conn_table.duration_points = conn_table.end_idx - conn_table.start_idx + 1;
conn_table.duration_min = conn_table.duration_points * dt_minutes;
conn_table.start_md = data.MD(merged_starts);
conn_table.start_time = drilling_data.time(merged_starts);

%% Rebuild final mask from merged Connection intervals
conn_mask = false(n, 1);
for i = 1:n_conn
    conn_mask(merged_starts(i):merged_ends(i)) = true;
end

if is_verbose_logging(config)
    fprintf('    Detected Connections: %d (mask: %.1f%% of timeline)\n', ...
            n_conn, sum(conn_mask)/n*100);
end

end

function p = resolve_connection_params(config)
    defaults = get_default_config();
    p = defaults.connections;
    if isfield(config, 'connections') && isstruct(config.connections)
        fields = fieldnames(p);
        for k = 1:numel(fields)
            f = fields{k};
            if isfield(config.connections, f) && ~isempty(config.connections.(f))
                p.(f) = config.connections.(f);
            end
        end
    end
end
