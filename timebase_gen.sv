`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: timebase_gen
// Description: 全局时基发生器。基于100MHz系统时钟，
//              产生1ms和10ms的单周期时钟使能脉冲（Tick）。
//              在下游模块（比如你的秒表计数器）中，我们用 100MHz 的主时钟触发，把这个 10ns 的脉冲作为 if 条件。
//////////////////////////////////////////////////////////////////////////////////

module timebase_gen #(
    parameter CLK_FREQ = 100_000_000 // 系统时钟频率 100MHz
)(
    input  wire clk,         // 系统主时钟，100MHz
    input  wire rst_n,       // 异步复位，低电平有效
    output reg  tick_1ms,    // 1ms 使能脉冲 (高电平维持10ns)
    output reg  tick_10ms    // 10ms 使能脉冲 (高电平维持10ns)
);

    // 1ms 需要的计数值 = 100,000,000 / 1000 = 100,000。
    // 从 0 开始计数，最大值为 99,999。
    localparam CNT_1MS_MAX = CLK_FREQ / 1000 - 1;
    
    // 99,999 的二进制需要 17 位宽
    reg [16:0] cnt_1ms;
    
    // 10ms 只需要在 1ms 的基础上数 10 次。从 0 开始计，最大值为 9。
    // 9 的二进制需要 4 位宽
    reg [3:0]  cnt_10ms;


    // 生成 1ms 单周期脉冲 (tick_1ms)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt_1ms  <= 17'd0;
            tick_1ms <= 1'b0;
        end else begin
            if (cnt_1ms == CNT_1MS_MAX) begin
                cnt_1ms  <= 17'd0;
                tick_1ms <= 1'b1;  // 达到1ms，拉高一个周期
            end else begin
                cnt_1ms  <= cnt_1ms + 1'b1;
                tick_1ms <= 1'b0;  // 其他时间保持为低
            end
        end
    end

    // 基于 1ms 脉冲级联生成 10ms 单周期脉冲 (tick_10ms)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt_10ms  <= 4'd0;
            tick_10ms <= 1'b0;
        end else begin
            // 关键点：只在 tick_1ms 有效的那个时钟周期才进行判断和累加
            if (tick_1ms) begin
                if (cnt_10ms == 4'd9) begin
                    cnt_10ms  <= 4'd0;
                    tick_10ms <= 1'b1; // 达到10ms，拉高一个周期
                end else begin
                    cnt_10ms  <= cnt_10ms + 1'b1;
                    tick_10ms <= 1'b0;
                end
            end else begin
                // 非 tick_1ms 周期，脉冲必须拉低，确保它是严格的单周期脉冲
                tick_10ms <= 1'b0;
            end
        end
    end

endmodule