`timescale 1ns/1ps
// 阴性对照：把每个请求者都直接当成授权者，不做优先级挑选也不做互斥屏蔽。
// 多主同时请求时会出现多根 grant 同时为 1，用来看 onehot0 断言能不能当场抓住。
module bad_arbiter_multi_grant #(
    parameter N = 4
)(
    input  wire [N-1:0] req,
    output wire [N-1:0] grant
);
    assign grant = req;
endmodule
