on run argv
  set calName to item 1 of argv
  set evSummary to item 2 of argv
  set startStr to item 3 of argv
  set endStr to item 4 of argv
  set evLocation to item 5 of argv
  set evDescription to item 6 of argv
  set isAllDay to ((item 7 of argv) is "true")

  set startDate to my parseCalDate(startStr)
  set endDate to my parseCalDate(endStr)

  if isAllDay then
    set startDate to my startOfDay(startDate)
    set endDate to my startOfDay(endDate)
    if endDate < startDate then set endDate to startDate
  else
    if endDate ≤ startDate then set endDate to startDate + 1 * hours
  end if

  tell application "Calendar"
    set targetCal to missing value
    try
      set targetCal to calendar named calName
    end try
    if targetCal is missing value then
      repeat with c in calendars
        if (name of c) contains calName then
          set targetCal to c
          exit repeat
        end if
      end repeat
    end if
    if targetCal is missing value then error "Calendar not found: " & calName

    if isAllDay then
      set newEvent to make new event at end of events of targetCal with properties {summary:evSummary, start date:startDate, end date:endDate, allday event:true, location:evLocation, description:evDescription}
    else
      set newEvent to make new event at end of events of targetCal with properties {summary:evSummary, start date:startDate, end date:endDate, location:evLocation, description:evDescription}
    end if
    return "Created event: " & (uid of newEvent)
  end tell
end run

on parseCalDate(s)
  set y to (text 1 thru 4 of s) as integer
  set m to (text 6 thru 7 of s) as integer
  set d to (text 9 thru 10 of s) as integer
  set hh to 0
  set mm to 0
  if (length of s) ≥ 16 then
    set hh to (text 12 thru 13 of s) as integer
    set mm to (text 15 thru 16 of s) as integer
  end if
  set theDate to current date
  set day of theDate to 1
  set year of theDate to y
  set month of theDate to m
  set day of theDate to d
  set hours of theDate to hh
  set minutes of theDate to mm
  set seconds of theDate to 0
  return theDate
end parseCalDate

on startOfDay(theDate)
  set hours of theDate to 0
  set minutes of theDate to 0
  set seconds of theDate to 0
  return theDate
end startOfDay
