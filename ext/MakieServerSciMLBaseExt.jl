module MakieServerSciMLBaseExt

using MakieServer: MakieServer
using SciMLBase: SciMLBase

MakieServer.include_extension(@__MODULE__, SciMLBase)

end
