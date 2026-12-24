{
    # GET  /arena/rules  the Rule Maker form
    # POST /arena/rules  saves one rule to data/GameRules.json, then shows the form again
    # The file has the same shape as module/Game2026/GameRules.json (including the spelling of
    # its keys). It lives in data/ so that saving a rule never changes a file tracked by git.
    # Saving a rule ID that is already in the file replaces that rule.
    $path = './data/GameRules.json'
    # Foul levels, from "module/Game2026/Grade Ranking"
    $grades = @('No foul', 'Minor foul', 'Minor foul with yellow card', 'Major foul', 'Major foul with red card', 'Disqualified')

    $form = @{ RuleID = ''; Title = ''; Short = ''; Long = ''; Ranking = '1'; Enhanced = '0'; Visability = 'false' }
    $message = ''
    $failed = $false

    if ($WebEvent.Method -eq 'post') {
        foreach ($key in @($form.Keys)) { $form[$key] = ([string]$WebEvent.Data[$key]).Trim() }
        $form.RuleID = $form.RuleID.ToUpper()

        $problem = if ($form.RuleID -notmatch '^[A-Z]{1,3}[0-9]{1,4}[A-Z]?$') { 'Rule ID must look like G401.' }
        elseif (-not $form.Short) { 'Short Description is required.' }
        elseif ($form.Ranking -notmatch '^[0-5]$') { 'Pick a Foul Level.' }
        elseif ($form.Enhanced -notmatch '^[0-5]$') { 'Pick a Repeated level.' }
        elseif ($form.Visability -notin @('true', 'false')) { 'Pick if the rule is visible on the dashboard.' }

        if ($problem) {
            $failed = $true
            $message = "Not saved. $problem"
        } else {
            Enter-PodeLockable -Name 'GameRulesLock'
            try {
                $rules = [ordered]@{}
                if (Test-Path -Path $path) {
                    # a file that can't be read stops the save, so it is never overwritten
                    try { $rules = Get-Content -Path $path -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop }
                    catch { throw "data/GameRules.json is not valid JSON. Fix or remove that file, then save again. ($($_.Exception.Message))" }
                    if ($rules -isnot [System.Collections.IDictionary]) { throw "data/GameRules.json is not a list of rules" }
                }
                $verb = if ($rules.Contains($form.RuleID)) { 'Updated' } else { 'Added' }
                $rules[$form.RuleID] = [ordered]@{
                    title           = $form.Title
                    shortDescrition = $form.Short
                    description     = $form.Long
                    Grade           = [int]$form.Ranking
                    EnhancedGrade   = [int]$form.Enhanced
                    visable         = ($form.Visability -eq 'true')
                }
                $rules | ConvertTo-Json -Depth 5 | Set-Content -Path "$path.tmp" -ErrorAction Stop
                Move-Item -Path "$path.tmp" -Destination $path -Force -ErrorAction Stop
                $message = "$verb rule $($form.RuleID). $($rules.Count) saved in data/GameRules.json."
                $form = @{ RuleID = ''; Title = ''; Short = ''; Long = ''; Ranking = '1'; Enhanced = '0'; Visability = 'false' }
            }
            catch {
                Write-WZLog "Rule $($form.RuleID) not saved: $($_.Exception.Message)" -Level Error -Source 'arena'
                $failed = $true
                $message = "Not saved. $($_.Exception.Message)"
            }
            finally { Exit-PodeLockable -Name 'GameRulesLock' }
        }
    }

    $options = {
        param($selected)
        for ($i = 0; $i -lt $grades.Count; $i++) {
            '<option value="{0}"{1}>{0} - {2}</option>' -f $i, $(if ("$i" -eq $selected) { ' selected' }), $grades[$i]
        }
    }
    $view = @{
        Message         = [System.Net.WebUtility]::HtmlEncode($message)
        MessageClass    = if ($failed) { 'error' } else { 'ok' }
        RankingOptions  = (& $options $form.Ranking) -join ''
        EnhancedOptions = (& $options $form.Enhanced) -join ''
        VisibleSelected = if ($form.Visability -eq 'true') { 'selected' } else { '' }
    }
    foreach ($key in 'RuleID', 'Title', 'Short', 'Long') { $view[$key] = [System.Net.WebUtility]::HtmlEncode($form[$key]) }
    Write-PodeViewResponse -Path 'ruleMaker' -Folder 'arena' -Data $view
}
