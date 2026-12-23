require_relative "asc"
abort "No App Store Connect app for com.alexmagri.utter" if ASC.call("apps?filter[bundleId]=com.alexmagri.utter")["data"].empty?
puts "App Store Connect key works"
