function tf = is_verbose_logging(arg)
% IS_VERBOSE_LOGGING Resolve whether console progress logging is enabled.
%
% Syntax:
%   tf = is_verbose_logging()
%   tf = is_verbose_logging(config)
%   tf = is_verbose_logging(verbose)
%
% Inputs:
%   arg - Optional configuration struct (honors arg.runtime.verbose when present)
%         or logical/numeric scalar flag. Defaults to true when omitted or empty.
%
% Output:
%   tf  - logical scalar indicating whether console progress messages should print.

    tf = true;
    if nargin < 1 || isempty(arg)
        return;
    end

    if islogical(arg) || isnumeric(arg)
        tf = logical(arg(1));
    elseif isstruct(arg) && isfield(arg, 'runtime') && isstruct(arg.runtime) && ...
            isfield(arg.runtime, 'verbose') && ~isempty(arg.runtime.verbose)
        tf = logical(arg.runtime.verbose);
    end
end
