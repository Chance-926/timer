`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: seg_driver
// Description: 数码管动态扫描驱动引擎（靠右对齐）。
//              完成 BCD 码到 7 段码的翻译，并利用 1ms 节拍实现视觉暂留扫描。
//////////////////////////////////////////////////////////////////////////////////

module seg_driver (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        tick_1ms,    // 1ms 物理扫描基准
    
    // 数据源 
    input  wire        disp_mode,   // 来自 main_fsm ， 0: 显示实时时间, 1: 显示跑圈时间
    input  wire [23:0] bcd_time,    // 来自 time_bcd_counter ，核心计数器传来的实时时间
    input  wire [23:0] lap_time,    // 来自 lap_memory ，跑圈存储器传来的记录时间
    
    // 物理引脚输出 
    output wire [7:0]  seg_cs_pin,     // 位选引脚 (DIG0~DIG7)，高电平点亮
    output wire [7:0]  seg_data_0_pin, // 左侧 4 位段选引脚 ({DP,G,F,E,D,C,B,A})
    output wire [7:0]  seg_data_1_pin  // 右侧 4 位段选引脚 ({DP,G,F,E,D,C,B,A})
);

    // =========================================================================
    // 第一车间：数据源多路选择 (Data Routing)
    // 根据状态机的指令，决定当前屏幕是“直播”还是“录播”
    // =========================================================================
    wire [23:0] display_data = disp_mode ? lap_time : bcd_time;

    // =========================================================================
    // 第二车间：循环点亮数位
    // =========================================================================
    reg [2:0] scan_cnt; // 3位计数器，0~7循环，作为“扫描指挥棒”
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            scan_cnt <= 3'd0;
        end else if (tick_1ms) begin
            scan_cnt <= scan_cnt + 1'b1;
        end
    end

    // =========================================================================
    // 第三车间：数据切片与动态位选生成
    // =========================================================================
    reg [3:0] current_bcd;  // 当前 1 毫秒需要译码的单个数字
    reg       dp_en;        // 小数点使能标志
    reg       digit_en;     // 数码管使能标志 (处理靠右对齐的消隐)
    
    always @(*) begin
        case (scan_cnt)
            // 右对齐排布：最低位在右(0)，最高位在左(5)，6和7熄灭
            3'd0: begin current_bcd = display_data[3:0];   dp_en = 1'b0; digit_en = 1'b1; end // ms_l
            3'd1: begin current_bcd = display_data[7:4];   dp_en = 1'b0; digit_en = 1'b1; end // ms_h
            3'd2: begin current_bcd = display_data[11:8];  dp_en = 1'b1; digit_en = 1'b1; end // sec_l (带点 SS.)
            3'd3: begin current_bcd = display_data[15:12]; dp_en = 1'b0; digit_en = 1'b1; end // sec_h
            3'd4: begin current_bcd = display_data[19:16]; dp_en = 1'b1; digit_en = 1'b1; end // min_l (带点 MM.)
            3'd5: begin current_bcd = display_data[23:20]; dp_en = 1'b0; digit_en = 1'b1; end // min_h
            3'd6: begin current_bcd = 4'h0;                dp_en = 1'b0; digit_en = 1'b0; end // Blank
            3'd7: begin current_bcd = 4'h0;                dp_en = 1'b0; digit_en = 1'b0; end // Blank
            default: begin current_bcd = 4'h0;             dp_en = 1'b0; digit_en = 1'b0; end
        endcase
    end
    
    // 生成位选片选信号：高电平有效。
    // 如果 digit_en 为 1，则把 1 左移 scan_cnt 位；否则全 0 熄灭。
    assign seg_cs_pin = digit_en ? (8'b0000_0001 << scan_cnt) : 8'h00;

    // =========================================================================
    // 第四车间：硬件译码字典 (BCD to 7-Segment)
    // =========================================================================
    reg [6:0] seg_decoded;
    
    always @(*) begin
        // 共阴极译码表：1 为亮，0 为灭
        // 顺序：{G, F, E, D, C, B, A}
        case (current_bcd)
            4'h0: seg_decoded = 7'b0111111; // 0x3F
            4'h1: seg_decoded = 7'b0000110; // 0x06
            4'h2: seg_decoded = 7'b1011011; // 0x5B
            4'h3: seg_decoded = 7'b1001111; // 0x4F
            4'h4: seg_decoded = 7'b1100110; // 0x66
            4'h5: seg_decoded = 7'b1101101; // 0x6D
            4'h6: seg_decoded = 7'b1111101; // 0x7D
            4'h7: seg_decoded = 7'b0000111; // 0x07
            4'h8: seg_decoded = 7'b1111111; // 0x7F
            4'h9: seg_decoded = 7'b1101111; // 0x6F
            default: seg_decoded = 7'b0000000;
        endcase
    end

    // =========================================================================
    // EGO1 硬件特性适配：总线镜像
    // 将译码结果与小数点标志拼接成 8-bit ({DP, G~A})，然后同时送到两组段选线上。
    // 硬件的物理片选 (seg_cs_pin) 会决定最终哪一组的哪个数码管真正亮起。
    // =========================================================================
    wire [7:0] final_seg_data = {dp_en, seg_decoded};
    
    assign seg_data_0_pin = final_seg_data;
    assign seg_data_1_pin = final_seg_data;

endmodule