-- Opens one of this repository's console scripts: the .bat on Windows, the .sh in Terminal on macOS
return function(folder, name)
    if reaper.GetOS():match("^Win") then
        -- cmd strips the outer quotes, which keeps paths with spaces and parentheses intact
        os.execute(string.format('""%s%s.bat""', folder, name))
    else
        os.execute(string.format('open -a Terminal "%s%s.sh"', folder, name))
    end
end
