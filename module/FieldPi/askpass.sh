#!/bin/sh
# ssh runs this to ask for the password. Get-FPKeyOverSsh puts it in the environment.
printf '%s\n' "$WZ_SSH_PASSWORD"
