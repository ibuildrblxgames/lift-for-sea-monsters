local both=table.clone(require(script.Parent:WaitForChild("CosmicA",12)))
for k,v in pairs(require(script.Parent:WaitForChild("CosmicB",12))) do both[k]=v end
return both
