-- Points are the eight padded bounds corners, expressed in camera axes relative to body center.
-- +Z points toward the camera. Keeps different silhouettes readable from every perspective.
local Fit={}
function Fit.distance(points,fov,aspect,occupancy)
    assert(#points==8 and fov>=20 and fov<=90 and aspect>0 and occupancy>0 and occupancy<1)
    local vertical=math.tan(math.rad(fov)*.5)*occupancy
    local horizontal=vertical*aspect
    local distance=.1
    for _,p in ipairs(points) do
        distance=math.max(distance,p.Z+math.max(math.abs(p.X)/horizontal,math.abs(p.Y)/vertical)+.1)
    end
    return distance
end
return table.freeze(Fit)
