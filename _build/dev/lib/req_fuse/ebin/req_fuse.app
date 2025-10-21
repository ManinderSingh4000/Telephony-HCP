{application,req_fuse,
             [{modules,['Elixir.ReqFuse','Elixir.ReqFuse.Steps.Fuse',
                        'Elixir.ReqFuse.Telemetry']},
              {optional_applications,[]},
              {applications,[kernel,stdlib,elixir,logger,fuse,req,telemetry]},
              {description,"ReqFuse provides circuit-breaking functionality, using fuse, for HTTP requests that use Req.\nReq: https://github.com/wojtekmach/req\nFuse: ttps://github.com/jlouis/fuse\n"},
              {registered,[]},
              {vsn,"0.3.2"}]}.
