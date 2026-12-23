# Makes the account holder an internal tester and shows where the latest builds are. Safe to run again.
require_relative "asc"
app = ASC.call("apps?filter[bundleId]=com.alexmagri.utter")["data"].first["id"]
group = ASC.call("apps/#{app}/betaGroups")["data"].find { |g| g["attributes"]["isInternalGroup"] } ||
  ASC.call("betaGroups", { data: { type: "betaGroups",
    attributes: { name: "Me", isInternalGroup: true, hasAccessToAllBuilds: true },
    relationships: { app: { data: { type: "apps", id: app } } } } })["data"]
puts "group: #{group["attributes"]["name"]}, all builds: #{group["attributes"]["hasAccessToAllBuilds"]}"
if ASC.call("betaGroups/#{group["id"]}/betaTesters")["data"].empty?
  me = ASC.call("users?limit=50")["data"].find { |u| u["attributes"]["roles"].include?("ACCOUNT_HOLDER") }["attributes"]
  ASC.call("betaTesters", { data: { type: "betaTesters",
    attributes: { email: me["username"], firstName: me["firstName"], lastName: me["lastName"] },
    relationships: { betaGroups: { data: [{ type: "betaGroups", id: group["id"] }] } } } })
end
puts "testers: " + ASC.call("betaGroups/#{group["id"]}/betaTesters")["data"].map { |t| "#{t["attributes"]["firstName"]} (#{t["attributes"]["state"]})" }.join(", ")
builds = ASC.call("builds?filter[app]=#{app}&include=buildBetaDetail&sort=-uploadedDate&limit=3")
details = (builds["included"] || []).to_h { |d| [d["id"], d["attributes"]["internalBuildState"]] }
puts "no builds visible yet" if builds["data"].empty?
builds["data"].each { |b| puts "build #{b["attributes"]["version"]}: #{b["attributes"]["processingState"]}, #{details[b.dig("relationships", "buildBetaDetail", "data", "id")]}" }
