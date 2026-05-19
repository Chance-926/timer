`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Module Name: timer_top
// Description: EGO1 秒表项目顶层文件。
//              负责连接时基、消抖、计数、存储、状态机和数码管显示模块。
//              处理了 EGO1 硬件复位极性，以及端口映射。
//////////////////////////////////////////////////////////////////////////////////

//？输入方式待定
//？代码位置和物理位置反了

module timer_top (
    // --- 时钟与复位 ---
    input  wire        sys_clk_in,      // 100MHz 晶振输入 (P17)
    input  wire        sys_rst_n,       // S6 按键 (P15，物理按下时为高电平)

    // --- 人机交互输入 ---
    input  wire [4:0]  btn_pin,         // S0~S4 通用按键 (高电平有效)
    input  wire [7:0]  sw_pin,          // SW0~SW7 拨码开关 (用于倒数秒数设定)  0-7:P5-R1   
    input  wire [7:0]  dip_pin,         // SW8~SW15 拨码开关 (其中 SW15 为模式切换)  0-7:U3-T5（T5是切换开关）

    // --- 状态指示灯 ---
    output wire [7:0]  led_pin,         // LED0~LED7 (高电平点亮)  0-7:F6-K2

    // --- 数码管显示输出 ---
    output wire [7:0]  seg_cs_pin,      // 8 位数码管位选 (高电平有效)  0-7:G6-G2 （已更改管脚约束）  
    output wire [7:0]  seg_data_0_pin,  // 左侧 4 位段选 B4-D5 
    output wire [7:0]  seg_data_1_pin   // 右侧 4 位段选 D4-H2
);

    // =========================================================================
    // 1. 信号预处理与协议适配
    // =========================================================================
    wire rst_n = sys_rst_n;

    // 【按键提取】: 提取出需要的 S4(跑圈), S2(启动), S0(停止)
    wire [2:0] key_in_bus = {btn_pin[4], btn_pin[2], btn_pin[0]};
    
    // 【模式映射】: 使用最左侧的 SW7_P5 作为正数/倒数模式选择
    wire mode_sw = sw_pin[7];
    
    // 【数据拼接】: 从左到右 sw[7]-sw[0],dip[7]-dip[0]
    wire [23:0] load_data_bus = {
        1'b0, sw_pin[6:4], // 分高,用三位控制 
        sw_pin[3:0],       // 分低 
        dip_pin[7:4],        // 秒高 
        dip_pin[3:0],        // 秒低 
        8'h00               // 毫秒位强制填充为 0
    };


    // =========================================================================
    // 2. 内部线网声明 (Internal Wires)
    // =========================================================================
    // 时基网络
    wire tick_1ms;
    wire tick_10ms;
    
    // 消抖后脉冲网络
    wire [2:0] key_pulse_bus;
    wire s4_pulse = key_pulse_bus[2]; // 拆解总线
    wire s2_pulse = key_pulse_bus[1];
    wire s0_pulse = key_pulse_bus[0];

    // 控制流网络 (FSM 发出的指令)
    wire cnt_en, cnt_dir, load_en;
    wire lap_write_en, review_inc, review_rst;
    wire disp_mode;
    
    // 状态反馈网络
    wire alarm_flag;
    wire [1:0] read_index;

    // 数据流网络
    wire [23:0] current_bcd_time;
    wire [23:0] lap_read_data;


    // =========================================================================
    // 3. 子模块例化 (Sub-module Instantiation)
    // =========================================================================

    // 基础设施 1：时基发生器
    timebase_gen u_timebase_gen (
        .clk        (sys_clk_in),
        .rst_n      (rst_n),
        .tick_1ms   (tick_1ms),
        .tick_10ms  (tick_10ms)
    );

    // 基础设施 2：按键消抖阵列
    key_filter u_key_filter (
        .clk        (sys_clk_in),
        .rst_n      (rst_n),
        .tick_10ms  (tick_10ms),
        .key_in     (key_in_bus),      // 传入粗糙的物理按键
        .key_pulse  (key_pulse_bus)    // 输出干净的单周期脉冲
    );

    // 数据通路 1：核心 BCD 计数器
    time_bcd_counter u_time_bcd_counter (
        .clk        (sys_clk_in),
        .rst_n      (rst_n),
        .tick_10ms  (tick_10ms),
        .cnt_en     (cnt_en),
        .cnt_dir    (cnt_dir),
        .load_en    (load_en),
        .load_data  (load_data_bus),   // 接入刚才拼接好的拨码开关数据
        .bcd_out    (current_bcd_time),
        .alarm_flag (alarm_flag)
    );

    // 数据通路 2：跑圈存储器
    lap_memory u_lap_memory (
        .clk          (sys_clk_in),
        .rst_n        (rst_n),
        .current_time (current_bcd_time),
        .lap_write_en (lap_write_en),
        .review_inc   (review_inc),
        .review_rst   (review_rst),
        .read_data    (lap_read_data),
        .read_index   (read_index)
    );

    // 中枢控制 1：主状态机
    main_fsm u_main_fsm (
        .clk          (sys_clk_in),
        .rst_n        (rst_n),
        .tick_10ms    (tick_10ms),
        .s0_pulse     (s0_pulse),
        .s2_pulse     (s2_pulse),
        .s4_pulse     (s4_pulse),
        .mode_sw      (mode_sw),
        .alarm_flag   (alarm_flag),
        .read_index   (read_index),    // 接收读取索引，用于 LED 提示
        .cnt_en       (cnt_en),
        .cnt_dir      (cnt_dir),
        .load_en      (load_en),
        .lap_write_en (lap_write_en),
        .review_inc   (review_inc),
        .review_rst   (review_rst),
        .disp_mode    (disp_mode),
        .led_out      (led_pin)        // 直接驱动物理 LED
    );

    // 视觉表现 1：数码管动态扫描引擎
    seg_driver u_seg_driver (
        .clk            (sys_clk_in),
        .rst_n          (rst_n),
        .tick_1ms       (tick_1ms),
        .disp_mode      (disp_mode),
        .bcd_time       (current_bcd_time),
        .lap_time       (lap_read_data),
        .seg_cs_pin     (seg_cs_pin),
        .seg_data_0_pin (seg_data_0_pin),
        .seg_data_1_pin (seg_data_1_pin)
    );

endmodule