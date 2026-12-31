@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Console output is the user interface of these scripts
        'PSAvoidUsingWriteHost'
        # Internal helpers, not published cmdlets
        'PSUseShouldProcessForStateChangingFunctions'
    )
}
