def at_port: to_entries[] | select(.key | endswith(":" + $port));
def occupied:
  .TCP[$port] != null or any(.Web // {} | at_port; true) or
  any(.AllowFunnel // {} | at_port; .value);
if any(.Foreground[]?; occupied) then "conflict"
elif (occupied | not) then "absent"
elif .TCP[$port] == {"HTTPS": true}
  and ([.Web // {} | at_port] == [{"key": $hp, "value": {"Handlers": {"/": {"Proxy": $proxy}}}}])
  and (any(.AllowFunnel // {} | at_port; .value) | not)
then "present" else "conflict" end
