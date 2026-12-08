export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[];

export type Database = {
  billing: {
    Tables: {
      accounts: {
        Row: {
          created_at: string;
          id: string;
          name: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          name: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          name?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      costs: {
        Row: {
          created_at: string;
          effective_at: string;
          pricing: NonNullable<Json>;
          product: string;
          provider: string;
          quantity: number;
          unit: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          effective_at?: string;
          pricing: NonNullable<Json>;
          product: string;
          provider: string;
          quantity: number;
          unit: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          effective_at?: string;
          pricing?: NonNullable<Json>;
          product?: string;
          provider?: string;
          quantity?: number;
          unit?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      invoices: {
        Row: {
          created_at: string;
          id: string;
          organization_id: string;
          period_end: string | null;
          period_start: string | null;
          status: string;
          subtotal: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          organization_id: string;
          period_end?: string | null;
          period_start?: string | null;
          status?: string;
          subtotal?: number;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          organization_id?: string;
          period_end?: string | null;
          period_start?: string | null;
          status?: string;
          subtotal?: number;
          updated_at?: string;
        };
        Relationships: [];
      };
      invoices_items: {
        Row: {
          amount: number;
          created_at: string;
          id: string;
          invoice_id: string;
          ledger_id: string | null;
          plan_id: string | null;
          product_id: string | null;
          quantity: number;
          type: string;
          unit_price: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          amount: number;
          created_at?: string;
          id?: string;
          invoice_id: string;
          ledger_id?: string | null;
          plan_id?: string | null;
          product_id?: string | null;
          quantity: number;
          type: string;
          unit_price: number;
          updated_at?: string;
        };
        Update: {
          amount?: number;
          created_at?: string;
          id?: string;
          invoice_id?: string;
          ledger_id?: string | null;
          plan_id?: string | null;
          product_id?: string | null;
          quantity?: number;
          type?: string;
          unit_price?: number;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "invoices_items_invoice_id_fkey";
            columns: ["invoice_id"];
            isOneToOne: false;
            referencedRelation: "invoices";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "invoices_items_ledger_id_fkey";
            columns: ["ledger_id"];
            isOneToOne: false;
            referencedRelation: "ledger";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "invoices_items_plan_id_fkey";
            columns: ["plan_id"];
            isOneToOne: false;
            referencedRelation: "plans";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "invoices_items_product_id_fkey";
            columns: ["product_id"];
            isOneToOne: false;
            referencedRelation: "products";
            referencedColumns: ["id"];
          },
        ];
      };
      ledger: {
        Row: {
          agent_id: string | null;
          billable: boolean | null;
          created_at: string;
          id: string;
          message_id: string | null;
          metadata: Json | null;
          model: string | null;
          organization_id: string;
          product_id: string;
          provider: string | null;
          quantity: number;
          type: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          agent_id?: string | null;
          billable?: boolean | null;
          created_at?: string;
          id?: string;
          message_id?: string | null;
          metadata?: Json | null;
          model?: string | null;
          organization_id: string;
          product_id: string;
          provider?: string | null;
          quantity: number;
          type: string;
          updated_at?: string;
        };
        Update: {
          agent_id?: string | null;
          billable?: boolean | null;
          created_at?: string;
          id?: string;
          message_id?: string | null;
          metadata?: Json | null;
          model?: string | null;
          organization_id?: string;
          product_id?: string;
          provider?: string | null;
          quantity?: number;
          type?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "ledger_product_id_fkey";
            columns: ["product_id"];
            isOneToOne: false;
            referencedRelation: "products";
            referencedColumns: ["id"];
          },
        ];
      };
      payments: {
        Row: {
          account_id: string | null;
          amount: number;
          created_at: string;
          external_id: string | null;
          id: string;
          invoice_id: string;
          method: string | null;
          organization_id: string;
          status: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          account_id?: string | null;
          amount: number;
          created_at?: string;
          external_id?: string | null;
          id?: string;
          invoice_id: string;
          method?: string | null;
          organization_id: string;
          status?: string;
          updated_at?: string;
        };
        Update: {
          account_id?: string | null;
          amount?: number;
          created_at?: string;
          external_id?: string | null;
          id?: string;
          invoice_id?: string;
          method?: string | null;
          organization_id?: string;
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "payments_account_id_fkey";
            columns: ["account_id"];
            isOneToOne: false;
            referencedRelation: "accounts";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "payments_invoice_id_fkey";
            columns: ["invoice_id"];
            isOneToOne: false;
            referencedRelation: "invoices";
            referencedColumns: ["id"];
          },
        ];
      };
      plans: {
        Row: {
          active: boolean;
          billing_cycle: string | null;
          created_at: string;
          id: string;
          is_default: boolean;
          min_tier: number;
          price: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          active?: boolean;
          billing_cycle?: string | null;
          created_at?: string;
          id: string;
          is_default?: boolean;
          min_tier: number;
          price: number;
          updated_at?: string;
        };
        Update: {
          active?: boolean;
          billing_cycle?: string | null;
          created_at?: string;
          id?: string;
          is_default?: boolean;
          min_tier?: number;
          price?: number;
          updated_at?: string;
        };
        Relationships: [];
      };
      plans_products: {
        Row: {
          created_at: string;
          included: number | null;
          interval: string;
          plan_id: string;
          product_id: string;
          unit_price: number | null;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          included?: number | null;
          interval: string;
          plan_id: string;
          product_id: string;
          unit_price?: number | null;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          included?: number | null;
          interval?: string;
          plan_id?: string;
          product_id?: string;
          unit_price?: number | null;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "plans_products_plan_id_fkey";
            columns: ["plan_id"];
            isOneToOne: false;
            referencedRelation: "plans";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "plans_products_product_id_fkey";
            columns: ["product_id"];
            isOneToOne: false;
            referencedRelation: "products";
            referencedColumns: ["id"];
          },
        ];
      };
      products: {
        Row: {
          created_at: string;
          id: string;
          kind: string;
          name: string;
          unit: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id: string;
          kind: string;
          name: string;
          unit: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          kind?: string;
          name?: string;
          unit?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      subscriptions: {
        Row: {
          account_id: string | null;
          created_at: string;
          current_period_end: string | null;
          current_period_start: string | null;
          organization_id: string;
          plan_id: string | null;
          tier_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          account_id?: string | null;
          created_at?: string;
          current_period_end?: string | null;
          current_period_start?: string | null;
          organization_id: string;
          plan_id?: string | null;
          tier_id: string;
          updated_at?: string;
        };
        Update: {
          account_id?: string | null;
          created_at?: string;
          current_period_end?: string | null;
          current_period_start?: string | null;
          organization_id?: string;
          plan_id?: string | null;
          tier_id?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "subscriptions_account_id_fkey";
            columns: ["account_id"];
            isOneToOne: false;
            referencedRelation: "accounts";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "subscriptions_plan_id_fkey";
            columns: ["plan_id"];
            isOneToOne: false;
            referencedRelation: "plans";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "subscriptions_tier_id_fkey";
            columns: ["tier_id"];
            isOneToOne: false;
            referencedRelation: "tiers";
            referencedColumns: ["id"];
          },
        ];
      };
      tiers: {
        Row: {
          active: boolean;
          created_at: string;
          id: string;
          level: number;
          name: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          active?: boolean;
          created_at?: string;
          id: string;
          level?: number;
          name: string;
          updated_at?: string;
        };
        Update: {
          active?: boolean;
          created_at?: string;
          id?: string;
          level?: number;
          name?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      tiers_products: {
        Row: {
          cap: number | null;
          created_at: string;
          interval: string;
          product_id: string;
          tier_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          cap?: number | null;
          created_at?: string;
          interval: string;
          product_id: string;
          tier_id: string;
          updated_at?: string;
        };
        Update: {
          cap?: number | null;
          created_at?: string;
          interval?: string;
          product_id?: string;
          tier_id?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "tiers_products_product_id_fkey";
            columns: ["product_id"];
            isOneToOne: false;
            referencedRelation: "products";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "tiers_products_tier_id_fkey";
            columns: ["tier_id"];
            isOneToOne: false;
            referencedRelation: "tiers";
            referencedColumns: ["id"];
          },
        ];
      };
      usage: {
        Row: {
          created_at: string;
          interval: string;
          organization_id: string;
          period: string;
          product_id: string;
          quantity: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          interval?: string;
          organization_id: string;
          period?: string;
          product_id: string;
          quantity?: number;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          interval?: string;
          organization_id?: string;
          period?: string;
          product_id?: string;
          quantity?: number;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "usage_product_id_fkey";
            columns: ["product_id"];
            isOneToOne: false;
            referencedRelation: "products";
            referencedColumns: ["id"];
          },
        ];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      check_limit: {
        Args: { _amount?: number; _organization_id: string; _product_id: string };
        Returns: boolean;
      };
      update_usage: {
        Args: { _organization_id: string; _product_id: string; _quantity?: number };
        Returns: undefined;
      };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  crm: {
    Tables: {
      assignment_rules: {
        Row: {
          created_at: string;
          id: string;
          is_active: boolean;
          match_campaign_ref: string | null;
          match_language: string | null;
          match_source: string | null;
          organization_id: string;
          sort_order: number;
          team_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          is_active?: boolean;
          match_campaign_ref?: string | null;
          match_language?: string | null;
          match_source?: string | null;
          organization_id: string;
          sort_order?: number;
          team_id: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          is_active?: boolean;
          match_campaign_ref?: string | null;
          match_language?: string | null;
          match_source?: string | null;
          organization_id?: string;
          sort_order?: number;
          team_id?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "assignment_rules_team_fkey";
            columns: ["organization_id", "team_id"];
            isOneToOne: false;
            referencedRelation: "teams";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      audit_log: {
        Row: {
          action: string;
          actor_agent_id: string | null;
          actor_api_key_id: string | null;
          actor_type: string;
          actor_user_id: string | null;
          created_at: string;
          details: NonNullable<Json>;
          id: number;
          organization_id: string;
          request_id: string | null;
          target_id: string | null;
          target_type: string | null;
        };
        ComputedFields: never;
        Insert: {
          action: string;
          actor_agent_id?: string | null;
          actor_api_key_id?: string | null;
          actor_type: string;
          actor_user_id?: string | null;
          created_at?: string;
          details?: NonNullable<Json>;
          id?: never;
          organization_id: string;
          request_id?: string | null;
          target_id?: string | null;
          target_type?: string | null;
        };
        Update: {
          action?: string;
          actor_agent_id?: string | null;
          actor_api_key_id?: string | null;
          actor_type?: string;
          actor_user_id?: string | null;
          created_at?: string;
          details?: NonNullable<Json>;
          id?: never;
          organization_id?: string;
          request_id?: string | null;
          target_id?: string | null;
          target_type?: string | null;
        };
        Relationships: [];
      };
      campaign_recipients: {
        Row: {
          campaign_id: string;
          contact_id: string;
          created_at: string;
          id: string;
          message_id: string | null;
          organization_id: string;
          skip_reason: string | null;
          status: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          campaign_id: string;
          contact_id: string;
          created_at?: string;
          id?: string;
          message_id?: string | null;
          organization_id: string;
          skip_reason?: string | null;
          status?: string;
          updated_at?: string;
        };
        Update: {
          campaign_id?: string;
          contact_id?: string;
          created_at?: string;
          id?: string;
          message_id?: string | null;
          organization_id?: string;
          skip_reason?: string | null;
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "campaign_recipients_campaign_id_fkey";
            columns: ["campaign_id"];
            isOneToOne: false;
            referencedRelation: "campaigns";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "campaign_recipients_contact_id_fkey";
            columns: ["organization_id", "contact_id"];
            isOneToOne: false;
            referencedRelation: "contacts";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      campaigns: {
        Row: {
          approval_status: string;
          approved_at: string | null;
          approved_by: string | null;
          created_at: string;
          id: string;
          name: string;
          organization_address: string;
          organization_id: string;
          rejection_reason: string | null;
          scheduled_at: string | null;
          segment_id: string;
          status: string;
          template_language: string;
          template_name: string;
          updated_at: string;
          variable_mapping: NonNullable<Json>;
          _fan_out_campaign_batch: undefined | null;
        };
        ComputedFields: "_fan_out_campaign_batch";
        Insert: {
          approval_status?: string;
          approved_at?: string | null;
          approved_by?: string | null;
          created_at?: string;
          id?: string;
          name: string;
          organization_address: string;
          organization_id: string;
          rejection_reason?: string | null;
          scheduled_at?: string | null;
          segment_id: string;
          status?: string;
          template_language: string;
          template_name: string;
          updated_at?: string;
          variable_mapping?: NonNullable<Json>;
        };
        Update: {
          approval_status?: string;
          approved_at?: string | null;
          approved_by?: string | null;
          created_at?: string;
          id?: string;
          name?: string;
          organization_address?: string;
          organization_id?: string;
          rejection_reason?: string | null;
          scheduled_at?: string | null;
          segment_id?: string;
          status?: string;
          template_language?: string;
          template_name?: string;
          updated_at?: string;
          variable_mapping?: NonNullable<Json>;
        };
        Relationships: [
          {
            foreignKeyName: "campaigns_segment_id_fkey";
            columns: ["segment_id"];
            isOneToOne: false;
            referencedRelation: "segments";
            referencedColumns: ["id"];
          },
        ];
      };
      canned_replies: {
        Row: {
          content: string;
          created_at: string;
          id: string;
          name: string;
          organization_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          content: string;
          created_at?: string;
          id?: string;
          name: string;
          organization_id: string;
          updated_at?: string;
        };
        Update: {
          content?: string;
          created_at?: string;
          id?: string;
          name?: string;
          organization_id?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      contact_addresses: {
        Row: {
          address: string;
          contact_id: string;
          created_at: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
        };
        ComputedFields: never;
        Insert: {
          address: string;
          contact_id: string;
          created_at?: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
        };
        Update: {
          address?: string;
          contact_id?: string;
          created_at?: string;
          organization_id?: string;
          service?: Database["public"]["Enums"]["service"];
        };
        Relationships: [
          {
            foreignKeyName: "contact_addresses_contact_fkey";
            columns: ["organization_id", "contact_id"];
            isOneToOne: false;
            referencedRelation: "contacts";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      contact_tags: {
        Row: {
          contact_id: string;
          created_at: string;
          organization_id: string;
          tag_id: string;
        };
        ComputedFields: never;
        Insert: {
          contact_id: string;
          created_at?: string;
          organization_id: string;
          tag_id: string;
        };
        Update: {
          contact_id?: string;
          created_at?: string;
          organization_id?: string;
          tag_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "contact_tags_contact_fkey";
            columns: ["organization_id", "contact_id"];
            isOneToOne: false;
            referencedRelation: "contacts";
            referencedColumns: ["organization_id", "id"];
          },
          {
            foreignKeyName: "contact_tags_tag_fkey";
            columns: ["organization_id", "tag_id"];
            isOneToOne: false;
            referencedRelation: "tags";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      contacts: {
        Row: {
          created_at: string;
          custom_fields: NonNullable<Json>;
          display_name: string | null;
          first_touch_at: string | null;
          first_touch_referral: Json | null;
          id: string;
          last_touch_at: string | null;
          last_touch_referral: Json | null;
          locale: string | null;
          organization_id: string;
          updated_at: string;
          welcome_sent_at: string | null;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          custom_fields?: NonNullable<Json>;
          display_name?: string | null;
          first_touch_at?: string | null;
          first_touch_referral?: Json | null;
          id?: string;
          last_touch_at?: string | null;
          last_touch_referral?: Json | null;
          locale?: string | null;
          organization_id: string;
          updated_at?: string;
          welcome_sent_at?: string | null;
        };
        Update: {
          created_at?: string;
          custom_fields?: NonNullable<Json>;
          display_name?: string | null;
          first_touch_at?: string | null;
          first_touch_referral?: Json | null;
          id?: string;
          last_touch_at?: string | null;
          last_touch_referral?: Json | null;
          locale?: string | null;
          organization_id?: string;
          updated_at?: string;
          welcome_sent_at?: string | null;
        };
        Relationships: [];
      };
      contacts_consent: {
        Row: {
          address: string;
          created_at: string;
          id: string;
          keyword_matched: string | null;
          note: string | null;
          organization_address: string;
          organization_id: string;
          seq: number;
          service: Database["public"]["Enums"]["service"];
          source: string;
          status: string;
        };
        ComputedFields: never;
        Insert: {
          address: string;
          created_at?: string;
          id?: string;
          keyword_matched?: string | null;
          note?: string | null;
          organization_address: string;
          organization_id: string;
          seq?: never;
          service: Database["public"]["Enums"]["service"];
          source: string;
          status: string;
        };
        Update: {
          address?: string;
          created_at?: string;
          id?: string;
          keyword_matched?: string | null;
          note?: string | null;
          organization_address?: string;
          organization_id?: string;
          seq?: never;
          service?: Database["public"]["Enums"]["service"];
          source?: string;
          status?: string;
        };
        Relationships: [];
      };
      conversation_assignments: {
        Row: {
          agent_id: string;
          conversation_id: string;
          created_at: string;
          organization_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          agent_id: string;
          conversation_id: string;
          created_at?: string;
          organization_id: string;
          updated_at?: string;
        };
        Update: {
          agent_id?: string;
          conversation_id?: string;
          created_at?: string;
          organization_id?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      conversation_tags: {
        Row: {
          conversation_id: string;
          created_at: string;
          organization_id: string;
          tag_id: string;
        };
        ComputedFields: never;
        Insert: {
          conversation_id: string;
          created_at?: string;
          organization_id: string;
          tag_id: string;
        };
        Update: {
          conversation_id?: string;
          created_at?: string;
          organization_id?: string;
          tag_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "conversation_tags_tag_fkey";
            columns: ["organization_id", "tag_id"];
            isOneToOne: false;
            referencedRelation: "tags";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      disclaimer_versions: {
        Row: {
          created_at: string;
          created_by: string | null;
          id: string;
          kind: string;
          locale: string;
          organization_id: string;
          text: string;
          version: number;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          created_by?: string | null;
          id?: string;
          kind: string;
          locale: string;
          organization_id: string;
          text: string;
          version: number;
        };
        Update: {
          created_at?: string;
          created_by?: string | null;
          id?: string;
          kind?: string;
          locale?: string;
          organization_id?: string;
          text?: string;
          version?: number;
        };
        Relationships: [];
      };
      features: {
        Row: {
          category: string;
          created_at: string;
          description: string | null;
          key: string;
          kill_switch: boolean;
          label: string;
          sort_order: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          category?: string;
          created_at?: string;
          description?: string | null;
          key: string;
          kill_switch?: boolean;
          label: string;
          sort_order?: number;
          updated_at?: string;
        };
        Update: {
          category?: string;
          created_at?: string;
          description?: string | null;
          key?: string;
          kill_switch?: boolean;
          label?: string;
          sort_order?: number;
          updated_at?: string;
        };
        Relationships: [];
      };
      invitation_roles: {
        Row: {
          created_at: string;
          invitation_id: string;
          organization_id: string;
          role_id: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          invitation_id: string;
          organization_id: string;
          role_id: string;
        };
        Update: {
          created_at?: string;
          invitation_id?: string;
          organization_id?: string;
          role_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "invitation_roles_role_fkey";
            columns: ["organization_id", "role_id"];
            isOneToOne: false;
            referencedRelation: "roles";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      lead_drop_reasons: {
        Row: {
          created_at: string;
          id: string;
          is_preset: boolean;
          key: string;
          name: string;
          organization_id: string;
          sort_order: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          is_preset?: boolean;
          key: string;
          name: string;
          organization_id: string;
          sort_order?: number;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          is_preset?: boolean;
          key?: string;
          name?: string;
          organization_id?: string;
          sort_order?: number;
          updated_at?: string;
        };
        Relationships: [];
      };
      lead_event_mappings: {
        Row: {
          created_at: string;
          id: string;
          meta_event_name: string;
          organization_id: string;
          trigger_stage_id: string | null;
          trigger_status: string | null;
          trigger_type: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          meta_event_name: string;
          organization_id: string;
          trigger_stage_id?: string | null;
          trigger_status?: string | null;
          trigger_type: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          meta_event_name?: string;
          organization_id?: string;
          trigger_stage_id?: string | null;
          trigger_status?: string | null;
          trigger_type?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "lead_event_mappings_stage_fkey";
            columns: ["organization_id", "trigger_stage_id"];
            isOneToOne: false;
            referencedRelation: "lead_stages";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      lead_notes: {
        Row: {
          author_agent_id: string;
          body: string;
          created_at: string;
          id: string;
          lead_id: string;
          organization_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          author_agent_id: string;
          body: string;
          created_at?: string;
          id?: string;
          lead_id: string;
          organization_id: string;
          updated_at?: string;
        };
        Update: {
          author_agent_id?: string;
          body?: string;
          created_at?: string;
          id?: string;
          lead_id?: string;
          organization_id?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "lead_notes_lead_fkey";
            columns: ["lead_id"];
            isOneToOne: false;
            referencedRelation: "leads";
            referencedColumns: ["id"];
          },
        ];
      };
      lead_qualification_state: {
        Row: {
          asked_at: string | null;
          completed_at: string | null;
          created_at: string;
          current_question_key: string | null;
          last_nudged_at: string | null;
          lead_id: string;
          nudge_count: number;
          organization_id: string;
          updated_at: string;
          _send_nudge: undefined | null;
        };
        ComputedFields: "_send_nudge";
        Insert: {
          asked_at?: string | null;
          completed_at?: string | null;
          created_at?: string;
          current_question_key?: string | null;
          last_nudged_at?: string | null;
          lead_id: string;
          nudge_count?: number;
          organization_id: string;
          updated_at?: string;
        };
        Update: {
          asked_at?: string | null;
          completed_at?: string | null;
          created_at?: string;
          current_question_key?: string | null;
          last_nudged_at?: string | null;
          lead_id?: string;
          nudge_count?: number;
          organization_id?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "lead_qualification_state_lead_fkey";
            columns: ["lead_id"];
            isOneToOne: true;
            referencedRelation: "leads";
            referencedColumns: ["id"];
          },
        ];
      };
      lead_qualities: {
        Row: {
          created_at: string;
          id: string;
          is_preset: boolean;
          key: string;
          name: string;
          organization_id: string;
          sort_order: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          is_preset?: boolean;
          key: string;
          name: string;
          organization_id: string;
          sort_order?: number;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          is_preset?: boolean;
          key?: string;
          name?: string;
          organization_id?: string;
          sort_order?: number;
          updated_at?: string;
        };
        Relationships: [];
      };
      lead_stage_required_fields: {
        Row: {
          created_at: string;
          field_id: string;
          id: string;
          organization_id: string;
          stage_id: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          field_id: string;
          id?: string;
          organization_id: string;
          stage_id: string;
        };
        Update: {
          created_at?: string;
          field_id?: string;
          id?: string;
          organization_id?: string;
          stage_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "lead_stage_required_fields_field_fkey";
            columns: ["field_id"];
            isOneToOne: false;
            referencedRelation: "organization_pack_items";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "lead_stage_required_fields_stage_fkey";
            columns: ["organization_id", "stage_id"];
            isOneToOne: false;
            referencedRelation: "lead_stages";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      lead_stages: {
        Row: {
          created_at: string;
          id: string;
          is_preset: boolean;
          key: string;
          name: string;
          organization_id: string;
          sort_order: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          is_preset?: boolean;
          key: string;
          name: string;
          organization_id: string;
          sort_order?: number;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          is_preset?: boolean;
          key?: string;
          name?: string;
          organization_id?: string;
          sort_order?: number;
          updated_at?: string;
        };
        Relationships: [];
      };
      leads: {
        Row: {
          assigned_at: string | null;
          assigned_to: string | null;
          contact_id: string;
          created_at: string;
          custom_fields: NonNullable<Json>;
          deal_value: number | null;
          drop_reason_id: string | null;
          first_responded_at: string | null;
          first_response_due_at: string | null;
          id: string;
          organization_id: string;
          quality_id: string | null;
          score: number | null;
          source: string;
          stage_id: string | null;
          status: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          assigned_at?: string | null;
          assigned_to?: string | null;
          contact_id: string;
          created_at?: string;
          custom_fields?: NonNullable<Json>;
          deal_value?: number | null;
          drop_reason_id?: string | null;
          first_responded_at?: string | null;
          first_response_due_at?: string | null;
          id?: string;
          organization_id: string;
          quality_id?: string | null;
          score?: number | null;
          source: string;
          stage_id?: string | null;
          status?: string;
          updated_at?: string;
        };
        Update: {
          assigned_at?: string | null;
          assigned_to?: string | null;
          contact_id?: string;
          created_at?: string;
          custom_fields?: NonNullable<Json>;
          deal_value?: number | null;
          drop_reason_id?: string | null;
          first_responded_at?: string | null;
          first_response_due_at?: string | null;
          id?: string;
          organization_id?: string;
          quality_id?: string | null;
          score?: number | null;
          source?: string;
          stage_id?: string | null;
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "leads_contact_fkey";
            columns: ["organization_id", "contact_id"];
            isOneToOne: true;
            referencedRelation: "contacts";
            referencedColumns: ["organization_id", "id"];
          },
          {
            foreignKeyName: "leads_drop_reason_fkey";
            columns: ["organization_id", "drop_reason_id"];
            isOneToOne: false;
            referencedRelation: "lead_drop_reasons";
            referencedColumns: ["organization_id", "id"];
          },
          {
            foreignKeyName: "leads_quality_fkey";
            columns: ["organization_id", "quality_id"];
            isOneToOne: false;
            referencedRelation: "lead_qualities";
            referencedColumns: ["organization_id", "id"];
          },
          {
            foreignKeyName: "leads_stage_fkey";
            columns: ["organization_id", "stage_id"];
            isOneToOne: false;
            referencedRelation: "lead_stages";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      link_clicks: {
        Row: {
          created_at: string;
          id: string;
          ip_hash: string | null;
          is_bot: boolean;
          organization_id: string;
          tracked_link_id: string;
          user_agent: string | null;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          ip_hash?: string | null;
          is_bot?: boolean;
          organization_id: string;
          tracked_link_id: string;
          user_agent?: string | null;
        };
        Update: {
          created_at?: string;
          id?: string;
          ip_hash?: string | null;
          is_bot?: boolean;
          organization_id?: string;
          tracked_link_id?: string;
          user_agent?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "link_clicks_tracked_link_id_fkey";
            columns: ["tracked_link_id"];
            isOneToOne: false;
            referencedRelation: "tracked_links";
            referencedColumns: ["id"];
          },
        ];
      };
      link_tracker_config: {
        Row: {
          base_url: string;
          id: boolean;
        };
        ComputedFields: never;
        Insert: {
          base_url: string;
          id?: boolean;
        };
        Update: {
          base_url?: string;
          id?: boolean;
        };
        Relationships: [];
      };
      member_address_access: {
        Row: {
          address: string;
          agent_id: string;
          created_at: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
        };
        ComputedFields: never;
        Insert: {
          address: string;
          agent_id: string;
          created_at?: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
        };
        Update: {
          address?: string;
          agent_id?: string;
          created_at?: string;
          organization_id?: string;
          service?: Database["public"]["Enums"]["service"];
        };
        Relationships: [];
      };
      member_permission_overrides: {
        Row: {
          agent_id: string;
          created_at: string;
          granted: boolean;
          organization_id: string;
          permission: string;
        };
        ComputedFields: never;
        Insert: {
          agent_id: string;
          created_at?: string;
          granted: boolean;
          organization_id: string;
          permission: string;
        };
        Update: {
          agent_id?: string;
          created_at?: string;
          granted?: boolean;
          organization_id?: string;
          permission?: string;
        };
        Relationships: [
          {
            foreignKeyName: "member_permission_overrides_permission_fkey";
            columns: ["permission"];
            isOneToOne: false;
            referencedRelation: "permissions";
            referencedColumns: ["key"];
          },
        ];
      };
      member_roles: {
        Row: {
          agent_id: string;
          created_at: string;
          lead_scope: string | null;
          organization_id: string;
          role_id: string;
          updated_at: string;
          whatsapp_address: string | null;
        };
        ComputedFields: never;
        Insert: {
          agent_id: string;
          created_at?: string;
          lead_scope?: string | null;
          organization_id: string;
          role_id: string;
          updated_at?: string;
          whatsapp_address?: string | null;
        };
        Update: {
          agent_id?: string;
          created_at?: string;
          lead_scope?: string | null;
          organization_id?: string;
          role_id?: string;
          updated_at?: string;
          whatsapp_address?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "member_roles_role_fkey";
            columns: ["organization_id", "role_id"];
            isOneToOne: false;
            referencedRelation: "roles";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      notifications: {
        Row: {
          agent_id: string;
          body: string | null;
          created_at: string;
          id: string;
          kind: string;
          lead_id: string | null;
          organization_id: string;
          read_at: string | null;
          title: string;
        };
        ComputedFields: never;
        Insert: {
          agent_id: string;
          body?: string | null;
          created_at?: string;
          id?: string;
          kind: string;
          lead_id?: string | null;
          organization_id: string;
          read_at?: string | null;
          title: string;
        };
        Update: {
          agent_id?: string;
          body?: string | null;
          created_at?: string;
          id?: string;
          kind?: string;
          lead_id?: string | null;
          organization_id?: string;
          read_at?: string | null;
          title?: string;
        };
        Relationships: [
          {
            foreignKeyName: "notifications_lead_fkey";
            columns: ["lead_id"];
            isOneToOne: false;
            referencedRelation: "leads";
            referencedColumns: ["id"];
          },
        ];
      };
      organization_features: {
        Row: {
          created_at: string;
          enabled: boolean;
          expires_at: string | null;
          feature_key: string;
          id: string;
          organization_id: string;
          reason: string | null;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          enabled: boolean;
          expires_at?: string | null;
          feature_key: string;
          id?: string;
          organization_id: string;
          reason?: string | null;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          enabled?: boolean;
          expires_at?: string | null;
          feature_key?: string;
          id?: string;
          organization_id?: string;
          reason?: string | null;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "organization_features_feature_key_fkey";
            columns: ["feature_key"];
            isOneToOne: false;
            referencedRelation: "features";
            referencedColumns: ["key"];
          },
        ];
      };
      organization_pack_items: {
        Row: {
          created_at: string;
          id: string;
          is_customized: boolean;
          item_key: string;
          kind: string;
          organization_id: string;
          pack_value: Json | null;
          pack_version: number;
          removed_from_pack: boolean;
          sort_order: number;
          updated_at: string;
          value: NonNullable<Json>;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          is_customized?: boolean;
          item_key: string;
          kind: string;
          organization_id: string;
          pack_value?: Json | null;
          pack_version: number;
          removed_from_pack?: boolean;
          sort_order?: number;
          updated_at?: string;
          value: NonNullable<Json>;
        };
        Update: {
          created_at?: string;
          id?: string;
          is_customized?: boolean;
          item_key?: string;
          kind?: string;
          organization_id?: string;
          pack_value?: Json | null;
          pack_version?: number;
          removed_from_pack?: boolean;
          sort_order?: number;
          updated_at?: string;
          value?: NonNullable<Json>;
        };
        Relationships: [];
      };
      organization_packs: {
        Row: {
          applied_at: string;
          organization_id: string;
          pack_key: string;
          upgraded_at: string | null;
          version: number;
        };
        ComputedFields: never;
        Insert: {
          applied_at?: string;
          organization_id: string;
          pack_key: string;
          upgraded_at?: string | null;
          version: number;
        };
        Update: {
          applied_at?: string;
          organization_id?: string;
          pack_key?: string;
          upgraded_at?: string | null;
          version?: number;
        };
        Relationships: [
          {
            foreignKeyName: "organization_packs_version_fkey";
            columns: ["pack_key", "version"];
            isOneToOne: false;
            referencedRelation: "pack_versions";
            referencedColumns: ["pack_key", "version"];
          },
        ];
      };
      organization_profiles: {
        Row: {
          address: Json | null;
          created_at: string;
          deletion_requested_at: string | null;
          deletion_requested_by: string | null;
          legal_name: string | null;
          locale: string;
          organization_id: string;
          purge_after: string | null;
          registrations: NonNullable<Json>;
          require_mfa_for_admins: boolean;
          slug: string;
          status: string;
          support_email: string | null;
          support_phone: string | null;
          suspended_at: string | null;
          suspended_reason: string | null;
          timezone: string;
          updated_at: string;
          website: string | null;
        };
        ComputedFields: never;
        Insert: {
          address?: Json | null;
          created_at?: string;
          deletion_requested_at?: string | null;
          deletion_requested_by?: string | null;
          legal_name?: string | null;
          locale?: string;
          organization_id: string;
          purge_after?: string | null;
          registrations?: NonNullable<Json>;
          require_mfa_for_admins?: boolean;
          slug: string;
          status?: string;
          support_email?: string | null;
          support_phone?: string | null;
          suspended_at?: string | null;
          suspended_reason?: string | null;
          timezone?: string;
          updated_at?: string;
          website?: string | null;
        };
        Update: {
          address?: Json | null;
          created_at?: string;
          deletion_requested_at?: string | null;
          deletion_requested_by?: string | null;
          legal_name?: string | null;
          locale?: string;
          organization_id?: string;
          purge_after?: string | null;
          registrations?: NonNullable<Json>;
          require_mfa_for_admins?: boolean;
          slug?: string;
          status?: string;
          support_email?: string | null;
          support_phone?: string | null;
          suspended_at?: string | null;
          suspended_reason?: string | null;
          timezone?: string;
          updated_at?: string;
          website?: string | null;
        };
        Relationships: [];
      };
      outbox_events: {
        Row: {
          attempts: number;
          created_at: string;
          ctwa_clid: string;
          currency: string | null;
          event_name: string;
          event_time: string;
          id: string;
          last_attempt_at: string | null;
          lead_id: string;
          organization_address: string;
          organization_id: string;
          processed_at: string | null;
          processing_error: string | null;
          value: number | null;
        };
        ComputedFields: never;
        Insert: {
          attempts?: number;
          created_at?: string;
          ctwa_clid: string;
          currency?: string | null;
          event_name: string;
          event_time: string;
          id?: string;
          last_attempt_at?: string | null;
          lead_id: string;
          organization_address: string;
          organization_id: string;
          processed_at?: string | null;
          processing_error?: string | null;
          value?: number | null;
        };
        Update: {
          attempts?: number;
          created_at?: string;
          ctwa_clid?: string;
          currency?: string | null;
          event_name?: string;
          event_time?: string;
          id?: string;
          last_attempt_at?: string | null;
          lead_id?: string;
          organization_address?: string;
          organization_id?: string;
          processed_at?: string | null;
          processing_error?: string | null;
          value?: number | null;
        };
        Relationships: [
          {
            foreignKeyName: "outbox_events_lead_fkey";
            columns: ["lead_id"];
            isOneToOne: false;
            referencedRelation: "leads";
            referencedColumns: ["id"];
          },
        ];
      };
      pack_versions: {
        Row: {
          checksum: string;
          definition: NonNullable<Json>;
          pack_key: string;
          published_at: string;
          version: number;
        };
        ComputedFields: never;
        Insert: {
          checksum: string;
          definition: NonNullable<Json>;
          pack_key: string;
          published_at?: string;
          version: number;
        };
        Update: {
          checksum?: string;
          definition?: NonNullable<Json>;
          pack_key?: string;
          published_at?: string;
          version?: number;
        };
        Relationships: [
          {
            foreignKeyName: "pack_versions_pack_key_fkey";
            columns: ["pack_key"];
            isOneToOne: false;
            referencedRelation: "vertical_packs";
            referencedColumns: ["key"];
          },
        ];
      };
      permissions: {
        Row: {
          category: string;
          created_at: string;
          description: string;
          key: string;
          min_tier: Database["public"]["Enums"]["role"];
          sort_order: number;
        };
        ComputedFields: never;
        Insert: {
          category: string;
          created_at?: string;
          description: string;
          key: string;
          min_tier?: Database["public"]["Enums"]["role"];
          sort_order?: number;
        };
        Update: {
          category?: string;
          created_at?: string;
          description?: string;
          key?: string;
          min_tier?: Database["public"]["Enums"]["role"];
          sort_order?: number;
        };
        Relationships: [];
      };
      platform_admins: {
        Row: {
          granted_at: string;
          granted_by: string | null;
          user_id: string;
        };
        ComputedFields: never;
        Insert: {
          granted_at?: string;
          granted_by?: string | null;
          user_id: string;
        };
        Update: {
          granted_at?: string;
          granted_by?: string | null;
          user_id?: string;
        };
        Relationships: [];
      };
      platform_audit_log: {
        Row: {
          action: string;
          actor_user_id: string;
          created_at: string;
          details: NonNullable<Json>;
          id: number;
          target_id: string | null;
          target_type: string | null;
        };
        ComputedFields: never;
        Insert: {
          action: string;
          actor_user_id: string;
          created_at?: string;
          details?: NonNullable<Json>;
          id?: never;
          target_id?: string | null;
          target_type?: string | null;
        };
        Update: {
          action?: string;
          actor_user_id?: string;
          created_at?: string;
          details?: NonNullable<Json>;
          id?: never;
          target_id?: string | null;
          target_type?: string | null;
        };
        Relationships: [];
      };
      preset_lead_drop_reasons: {
        Row: {
          key: string;
          name: string;
          sort_order: number;
        };
        ComputedFields: never;
        Insert: {
          key: string;
          name: string;
          sort_order?: number;
        };
        Update: {
          key?: string;
          name?: string;
          sort_order?: number;
        };
        Relationships: [];
      };
      preset_lead_qualities: {
        Row: {
          key: string;
          name: string;
          sort_order: number;
        };
        ComputedFields: never;
        Insert: {
          key: string;
          name: string;
          sort_order?: number;
        };
        Update: {
          key?: string;
          name?: string;
          sort_order?: number;
        };
        Relationships: [];
      };
      preset_lead_stages: {
        Row: {
          key: string;
          name: string;
          sort_order: number;
        };
        ComputedFields: never;
        Insert: {
          key: string;
          name: string;
          sort_order?: number;
        };
        Update: {
          key?: string;
          name?: string;
          sort_order?: number;
        };
        Relationships: [];
      };
      preset_qualification_question_scores: {
        Row: {
          answer_value: string;
          field_key: string;
          pack_key: string;
          points: number;
        };
        ComputedFields: never;
        Insert: {
          answer_value: string;
          field_key: string;
          pack_key: string;
          points: number;
        };
        Update: {
          answer_value?: string;
          field_key?: string;
          pack_key?: string;
          points?: number;
        };
        Relationships: [
          {
            foreignKeyName: "preset_qualification_question_scores_pack_fkey";
            columns: ["pack_key"];
            isOneToOne: false;
            referencedRelation: "vertical_packs";
            referencedColumns: ["key"];
          },
        ];
      };
      preset_qualification_score_thresholds: {
        Row: {
          min_score: number;
          pack_key: string;
          quality_key: string;
          status: string;
        };
        ComputedFields: never;
        Insert: {
          min_score: number;
          pack_key: string;
          quality_key: string;
          status: string;
        };
        Update: {
          min_score?: number;
          pack_key?: string;
          quality_key?: string;
          status?: string;
        };
        Relationships: [
          {
            foreignKeyName: "preset_qualification_score_thresholds_pack_fkey";
            columns: ["pack_key"];
            isOneToOne: false;
            referencedRelation: "vertical_packs";
            referencedColumns: ["key"];
          },
          {
            foreignKeyName: "preset_qualification_score_thresholds_quality_fkey";
            columns: ["quality_key"];
            isOneToOne: false;
            referencedRelation: "preset_lead_qualities";
            referencedColumns: ["key"];
          },
        ];
      };
      preset_role_permissions: {
        Row: {
          permission: string;
          role_key: string;
        };
        ComputedFields: never;
        Insert: {
          permission: string;
          role_key: string;
        };
        Update: {
          permission?: string;
          role_key?: string;
        };
        Relationships: [
          {
            foreignKeyName: "preset_role_permissions_permission_fkey";
            columns: ["permission"];
            isOneToOne: false;
            referencedRelation: "permissions";
            referencedColumns: ["key"];
          },
          {
            foreignKeyName: "preset_role_permissions_role_key_fkey";
            columns: ["role_key"];
            isOneToOne: false;
            referencedRelation: "preset_roles";
            referencedColumns: ["key"];
          },
        ];
      };
      preset_roles: {
        Row: {
          description: string;
          key: string;
          lead_scope: string;
          name: string;
          sort_order: number;
          tier: Database["public"]["Enums"]["role"];
        };
        ComputedFields: never;
        Insert: {
          description: string;
          key: string;
          lead_scope?: string;
          name: string;
          sort_order?: number;
          tier: Database["public"]["Enums"]["role"];
        };
        Update: {
          description?: string;
          key?: string;
          lead_scope?: string;
          name?: string;
          sort_order?: number;
          tier?: Database["public"]["Enums"]["role"];
        };
        Relationships: [];
      };
      qualification_question_scores: {
        Row: {
          answer_value: string;
          created_at: string;
          field_key: string;
          id: string;
          organization_id: string;
          points: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          answer_value: string;
          created_at?: string;
          field_key: string;
          id?: string;
          organization_id: string;
          points: number;
          updated_at?: string;
        };
        Update: {
          answer_value?: string;
          created_at?: string;
          field_key?: string;
          id?: string;
          organization_id?: string;
          points?: number;
          updated_at?: string;
        };
        Relationships: [];
      };
      qualification_score_thresholds: {
        Row: {
          created_at: string;
          id: string;
          min_score: number;
          organization_id: string;
          quality_id: string | null;
          status: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          min_score: number;
          organization_id: string;
          quality_id?: string | null;
          status: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          min_score?: number;
          organization_id?: string;
          quality_id?: string | null;
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "qualification_score_thresholds_quality_fkey";
            columns: ["organization_id", "quality_id"];
            isOneToOne: false;
            referencedRelation: "lead_qualities";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      role_permissions: {
        Row: {
          created_at: string;
          organization_id: string;
          permission: string;
          role_id: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          organization_id: string;
          permission: string;
          role_id: string;
        };
        Update: {
          created_at?: string;
          organization_id?: string;
          permission?: string;
          role_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "role_permissions_permission_fkey";
            columns: ["permission"];
            isOneToOne: false;
            referencedRelation: "permissions";
            referencedColumns: ["key"];
          },
          {
            foreignKeyName: "role_permissions_role_fkey";
            columns: ["organization_id", "role_id"];
            isOneToOne: false;
            referencedRelation: "roles";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      roles: {
        Row: {
          created_at: string;
          description: string | null;
          id: string;
          is_locked: boolean;
          is_preset: boolean;
          key: string;
          lead_scope: string;
          name: string;
          organization_id: string;
          sort_order: number;
          tier: Database["public"]["Enums"]["role"];
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          description?: string | null;
          id?: string;
          is_locked?: boolean;
          is_preset?: boolean;
          key: string;
          lead_scope?: string;
          name: string;
          organization_id: string;
          sort_order?: number;
          tier: Database["public"]["Enums"]["role"];
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          description?: string | null;
          id?: string;
          is_locked?: boolean;
          is_preset?: boolean;
          key?: string;
          lead_scope?: string;
          name?: string;
          organization_id?: string;
          sort_order?: number;
          tier?: Database["public"]["Enums"]["role"];
          updated_at?: string;
        };
        Relationships: [];
      };
      segment_members: {
        Row: {
          added_at: string;
          contact_id: string;
          organization_id: string;
          segment_id: string;
        };
        ComputedFields: never;
        Insert: {
          added_at?: string;
          contact_id: string;
          organization_id: string;
          segment_id: string;
        };
        Update: {
          added_at?: string;
          contact_id?: string;
          organization_id?: string;
          segment_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "segment_members_contact_id_fkey";
            columns: ["contact_id"];
            isOneToOne: false;
            referencedRelation: "contacts";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "segment_members_segment_id_fkey";
            columns: ["segment_id"];
            isOneToOne: false;
            referencedRelation: "segments";
            referencedColumns: ["id"];
          },
        ];
      };
      segments: {
        Row: {
          available_after: string | null;
          created_at: string;
          criteria: NonNullable<Json>;
          id: string;
          name: string;
          organization_id: string;
          refreshed_at: string | null;
          source_bucket: string | null;
          source_campaign_id: string | null;
          type: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          available_after?: string | null;
          created_at?: string;
          criteria?: NonNullable<Json>;
          id?: string;
          name: string;
          organization_id: string;
          refreshed_at?: string | null;
          source_bucket?: string | null;
          source_campaign_id?: string | null;
          type: string;
          updated_at?: string;
        };
        Update: {
          available_after?: string | null;
          created_at?: string;
          criteria?: NonNullable<Json>;
          id?: string;
          name?: string;
          organization_id?: string;
          refreshed_at?: string | null;
          source_bucket?: string | null;
          source_campaign_id?: string | null;
          type?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "segments_source_campaign_id_fkey";
            columns: ["source_campaign_id"];
            isOneToOne: false;
            referencedRelation: "campaigns";
            referencedColumns: ["id"];
          },
        ];
      };
      send_rate_buckets: {
        Row: {
          capacity: number;
          organization_address: string;
          organization_id: string;
          refill_per_second: number;
          service: Database["public"]["Enums"]["service"];
          tokens: number;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          capacity: number;
          organization_address: string;
          organization_id: string;
          refill_per_second: number;
          service: Database["public"]["Enums"]["service"];
          tokens: number;
          updated_at?: string;
        };
        Update: {
          capacity?: number;
          organization_address?: string;
          organization_id?: string;
          refill_per_second?: number;
          service?: Database["public"]["Enums"]["service"];
          tokens?: number;
          updated_at?: string;
        };
        Relationships: [];
      };
      setting_definitions: {
        Row: {
          category: string;
          created_at: string;
          description: string | null;
          edit_permission: string;
          is_locked: boolean;
          key: string;
          label: string;
          pack_item_key: string | null;
          pack_item_kind: string | null;
          pack_item_path: string[];
          platform_default: NonNullable<Json>;
          schema: NonNullable<Json>;
          scopes: string[];
          sort_order: number;
        };
        ComputedFields: never;
        Insert: {
          category: string;
          created_at?: string;
          description?: string | null;
          edit_permission?: string;
          is_locked?: boolean;
          key: string;
          label: string;
          pack_item_key?: string | null;
          pack_item_kind?: string | null;
          pack_item_path?: string[];
          platform_default: NonNullable<Json>;
          schema: NonNullable<Json>;
          scopes?: string[];
          sort_order?: number;
        };
        Update: {
          category?: string;
          created_at?: string;
          description?: string | null;
          edit_permission?: string;
          is_locked?: boolean;
          key?: string;
          label?: string;
          pack_item_key?: string | null;
          pack_item_kind?: string | null;
          pack_item_path?: string[];
          platform_default?: NonNullable<Json>;
          schema?: NonNullable<Json>;
          scopes?: string[];
          sort_order?: number;
        };
        Relationships: [
          {
            foreignKeyName: "setting_definitions_edit_permission_fkey";
            columns: ["edit_permission"];
            isOneToOne: false;
            referencedRelation: "permissions";
            referencedColumns: ["key"];
          },
        ];
      };
      setting_values: {
        Row: {
          agent_id: string | null;
          created_at: string;
          id: string;
          organization_id: string;
          scope: string;
          setting_key: string;
          team_id: string | null;
          updated_at: string;
          updated_by: string | null;
          value: NonNullable<Json>;
        };
        ComputedFields: never;
        Insert: {
          agent_id?: string | null;
          created_at?: string;
          id?: string;
          organization_id: string;
          scope: string;
          setting_key: string;
          team_id?: string | null;
          updated_at?: string;
          updated_by?: string | null;
          value: NonNullable<Json>;
        };
        Update: {
          agent_id?: string | null;
          created_at?: string;
          id?: string;
          organization_id?: string;
          scope?: string;
          setting_key?: string;
          team_id?: string | null;
          updated_at?: string;
          updated_by?: string | null;
          value?: NonNullable<Json>;
        };
        Relationships: [
          {
            foreignKeyName: "setting_values_setting_key_fkey";
            columns: ["setting_key"];
            isOneToOne: false;
            referencedRelation: "setting_definitions";
            referencedColumns: ["key"];
          },
          {
            foreignKeyName: "setting_values_team_fkey";
            columns: ["organization_id", "team_id"];
            isOneToOne: false;
            referencedRelation: "teams";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      support_access_grants: {
        Row: {
          admin_id: string;
          expires_at: string;
          granted_at: string;
          id: string;
          organization_id: string;
          reason: string;
          revoked_at: string | null;
        };
        ComputedFields: never;
        Insert: {
          admin_id: string;
          expires_at: string;
          granted_at?: string;
          id?: string;
          organization_id: string;
          reason: string;
          revoked_at?: string | null;
        };
        Update: {
          admin_id?: string;
          expires_at?: string;
          granted_at?: string;
          id?: string;
          organization_id?: string;
          reason?: string;
          revoked_at?: string | null;
        };
        Relationships: [];
      };
      tags: {
        Row: {
          color: string;
          created_at: string;
          id: string;
          name: string;
          organization_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          color?: string;
          created_at?: string;
          id?: string;
          name: string;
          organization_id: string;
          updated_at?: string;
        };
        Update: {
          color?: string;
          created_at?: string;
          id?: string;
          name?: string;
          organization_id?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      tasks: {
        Row: {
          assigned_to: string | null;
          completed_at: string | null;
          created_at: string;
          due_at: string;
          id: string;
          lead_id: string;
          organization_id: string;
          reminder_sent_at: string | null;
          title: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          assigned_to?: string | null;
          completed_at?: string | null;
          created_at?: string;
          due_at: string;
          id?: string;
          lead_id: string;
          organization_id: string;
          reminder_sent_at?: string | null;
          title: string;
          updated_at?: string;
        };
        Update: {
          assigned_to?: string | null;
          completed_at?: string | null;
          created_at?: string;
          due_at?: string;
          id?: string;
          lead_id?: string;
          organization_id?: string;
          reminder_sent_at?: string | null;
          title?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "tasks_lead_fkey";
            columns: ["lead_id"];
            isOneToOne: false;
            referencedRelation: "leads";
            referencedColumns: ["id"];
          },
        ];
      };
      team_members: {
        Row: {
          agent_id: string;
          created_at: string;
          is_available: boolean;
          organization_id: string;
          team_id: string;
          weight: number;
        };
        ComputedFields: never;
        Insert: {
          agent_id: string;
          created_at?: string;
          is_available?: boolean;
          organization_id: string;
          team_id: string;
          weight?: number;
        };
        Update: {
          agent_id?: string;
          created_at?: string;
          is_available?: boolean;
          organization_id?: string;
          team_id?: string;
          weight?: number;
        };
        Relationships: [
          {
            foreignKeyName: "team_members_team_fkey";
            columns: ["organization_id", "team_id"];
            isOneToOne: false;
            referencedRelation: "teams";
            referencedColumns: ["organization_id", "id"];
          },
        ];
      };
      teams: {
        Row: {
          created_at: string;
          id: string;
          manager_agent_id: string | null;
          name: string;
          organization_id: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          manager_agent_id?: string | null;
          name: string;
          organization_id: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          manager_agent_id?: string | null;
          name?: string;
          organization_id?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      templates: {
        Row: {
          category: string;
          components: NonNullable<Json>;
          created_at: string;
          id: string;
          language: string;
          meta_id: string | null;
          name: string;
          organization_address: string;
          organization_id: string;
          pack_item_key: string | null;
          quality_score: string | null;
          rejection_reason: string | null;
          status: string;
          synced_at: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          category: string;
          components: NonNullable<Json>;
          created_at?: string;
          id?: string;
          language: string;
          meta_id?: string | null;
          name: string;
          organization_address: string;
          organization_id: string;
          pack_item_key?: string | null;
          quality_score?: string | null;
          rejection_reason?: string | null;
          status?: string;
          synced_at?: string;
          updated_at?: string;
        };
        Update: {
          category?: string;
          components?: NonNullable<Json>;
          created_at?: string;
          id?: string;
          language?: string;
          meta_id?: string | null;
          name?: string;
          organization_address?: string;
          organization_id?: string;
          pack_item_key?: string | null;
          quality_score?: string | null;
          rejection_reason?: string | null;
          status?: string;
          synced_at?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      tier_features: {
        Row: {
          created_at: string;
          feature_key: string;
          tier_id: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          feature_key: string;
          tier_id: string;
        };
        Update: {
          created_at?: string;
          feature_key?: string;
          tier_id?: string;
        };
        Relationships: [
          {
            foreignKeyName: "tier_features_feature_key_fkey";
            columns: ["feature_key"];
            isOneToOne: false;
            referencedRelation: "features";
            referencedColumns: ["key"];
          },
        ];
      };
      tracked_links: {
        Row: {
          campaign_id: string | null;
          campaign_recipient_id: string | null;
          created_at: string;
          destination_url: string;
          id: string;
          organization_id: string;
          token: string;
        };
        ComputedFields: never;
        Insert: {
          campaign_id?: string | null;
          campaign_recipient_id?: string | null;
          created_at?: string;
          destination_url: string;
          id?: string;
          organization_id: string;
          token: string;
        };
        Update: {
          campaign_id?: string | null;
          campaign_recipient_id?: string | null;
          created_at?: string;
          destination_url?: string;
          id?: string;
          organization_id?: string;
          token?: string;
        };
        Relationships: [
          {
            foreignKeyName: "tracked_links_campaign_id_fkey";
            columns: ["campaign_id"];
            isOneToOne: false;
            referencedRelation: "campaigns";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "tracked_links_campaign_recipient_id_fkey";
            columns: ["campaign_recipient_id"];
            isOneToOne: false;
            referencedRelation: "campaign_recipients";
            referencedColumns: ["id"];
          },
        ];
      };
      trial_bookings: {
        Row: {
          cancelled_at: string | null;
          confirmed_at: string;
          created_at: string;
          id: string;
          lead_id: string;
          organization_id: string;
          reminder_sent_at: string | null;
          slot_end: string;
          slot_start: string;
          status: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          cancelled_at?: string | null;
          confirmed_at?: string;
          created_at?: string;
          id?: string;
          lead_id: string;
          organization_id: string;
          reminder_sent_at?: string | null;
          slot_end: string;
          slot_start: string;
          status?: string;
          updated_at?: string;
        };
        Update: {
          cancelled_at?: string | null;
          confirmed_at?: string;
          created_at?: string;
          id?: string;
          lead_id?: string;
          organization_id?: string;
          reminder_sent_at?: string | null;
          slot_end?: string;
          slot_start?: string;
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "trial_bookings_lead_fkey";
            columns: ["lead_id"];
            isOneToOne: false;
            referencedRelation: "leads";
            referencedColumns: ["id"];
          },
        ];
      };
      vertical_packs: {
        Row: {
          created_at: string;
          description: string | null;
          is_default: boolean;
          key: string;
          name: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          description?: string | null;
          is_default?: boolean;
          key: string;
          name: string;
        };
        Update: {
          created_at?: string;
          description?: string | null;
          is_default?: boolean;
          key?: string;
          name?: string;
        };
        Relationships: [];
      };
      webhook_events: {
        Row: {
          attempts: number;
          created_at: string;
          dedupe_key: string;
          id: string;
          last_attempt_at: string | null;
          processed_at: string | null;
          processing_error: string | null;
          raw_body: string;
          received_at: string;
          service: Database["public"]["Enums"]["service"];
          signature_valid: boolean;
        };
        ComputedFields: never;
        Insert: {
          attempts?: number;
          created_at?: string;
          dedupe_key: string;
          id?: string;
          last_attempt_at?: string | null;
          processed_at?: string | null;
          processing_error?: string | null;
          raw_body: string;
          received_at?: string;
          service: Database["public"]["Enums"]["service"];
          signature_valid: boolean;
        };
        Update: {
          attempts?: number;
          created_at?: string;
          dedupe_key?: string;
          id?: string;
          last_attempt_at?: string | null;
          processed_at?: string | null;
          processing_error?: string | null;
          raw_body?: string;
          received_at?: string;
          service?: Database["public"]["Enums"]["service"];
          signature_valid?: boolean;
        };
        Relationships: [];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      _advance_to_trial_booked_stage: {
        Args: { p_lead_id: string; p_organization_id: string };
        Returns: undefined;
      };
      _attempt_campaign_recipient: {
        Args: {
          p_body_n: number;
          p_campaign: Omit<
            Database["crm"]["Tables"]["campaigns"]["Row"],
            Database["crm"]["Tables"]["campaigns"]["ComputedFields"]
          >;
          p_contact: Omit<
            Database["crm"]["Tables"]["contacts"]["Row"],
            Database["crm"]["Tables"]["contacts"]["ComputedFields"]
          >;
          p_header_n: number;
        };
        Returns: undefined;
      };
      _campaign_analytics_scope: { Args: { p_organization_id: string }; Returns: string };
      _campaign_failure_group: {
        Args: { p_category: string; p_code: number };
        Returns: string;
      };
      _campaign_hitting_marketing_limit: { Args: { p_campaign_id: string }; Returns: boolean };
      _campaign_recipient_outcomes: {
        Args: { p_campaign_id: string; p_visible_agents: string[] };
        Returns: {
          assigned_to: string;
          contact_id: string;
          delivered_at: string;
          error_code: number;
          failed_at: string;
          failure_group: string;
          first_click_at: string;
          lead_id: string;
          opted_out_at: string;
          pricing_category: string;
          pricing_type: string;
          read_at: string;
          recipient_id: string;
          recipient_status: string;
          replied_at: string;
          sent_at: string;
          skip_reason: string;
          stage_moved_at: string;
        }[];
      };
      _campaign_visible_agents: {
        Args: { p_organization_id: string; p_scope: string };
        Returns: string[];
      };
      _create_notification: {
        Args: {
          p_agent_id: string;
          p_body: string;
          p_kind: string;
          p_lead_id?: string;
          p_organization_id: string;
          p_title: string;
        };
        Returns: undefined;
      };
      _create_tracked_link: {
        Args: {
          p_campaign_id?: string;
          p_campaign_recipient_id?: string;
          p_destination_url: string;
          p_organization_id: string;
        };
        Returns: string;
      };
      _enqueue_conversion_event: {
        Args: {
          p_lead_id: string;
          p_organization_id: string;
          p_trigger_type: string;
          p_trigger_value: string;
        };
        Returns: undefined;
      };
      _ensure_assignment: {
        Args: { p_lead_id: string; p_organization_id: string };
        Returns: undefined;
      };
      _ensure_default_team: { Args: { p_organization_id: string }; Returns: string };
      _ensure_lead: {
        Args: { p_contact_id: string; p_organization_id: string; p_source: string };
        Returns: string;
      };
      _feature_enabled: {
        Args: { p_feature_key: string; p_organization_id: string };
        Returns: boolean;
      };
      _fan_out_campaign_batch: {
        Args: {
          p_campaign: Omit<
            Database["crm"]["Tables"]["campaigns"]["Row"],
            Database["crm"]["Tables"]["campaigns"]["ComputedFields"]
          >;
        };
        Returns: undefined;
      };
      _filter_contact_rows: {
        Args: { p_conditions: Json; p_organization_id: string };
        Returns: {
          created_at: string;
          custom_fields: NonNullable<Json>;
          display_name: string | null;
          first_touch_at: string | null;
          first_touch_referral: Json | null;
          id: string;
          last_touch_at: string | null;
          last_touch_referral: Json | null;
          locale: string | null;
          organization_id: string;
          updated_at: string;
          welcome_sent_at: string | null;
        }[];
        SetofOptions: {
          from: "*";
          to: "contacts";
          isOneToOne: false;
          isSetofReturn: true;
        };
      };
      _generate_short_token: { Args: { p_length?: number }; Returns: string };
      _lead_escalation_managers: {
        Args: { p_agent_id: string; p_organization_id: string };
        Returns: string[];
      };
      _lead_visible_to_caller: { Args: { p_lead_id: string }; Returns: boolean };
      _link_tracker_url: { Args: { p_token: string }; Returns: string };
      _match_assignment_rule: {
        Args: { p_lead_id: string; p_organization_id: string };
        Returns: string;
      };
      _message_error_code: { Args: { p_status: Json }; Returns: number };
      _move_legacy_whatsapp_tokens_to_vault: { Args: never; Returns: number };
      _next_qualification_question: {
        Args: { p_contact_id: string; p_organization_id: string };
        Returns: {
          created_at: string;
          id: string;
          is_customized: boolean;
          item_key: string;
          kind: string;
          organization_id: string;
          pack_value: Json | null;
          pack_version: number;
          removed_from_pack: boolean;
          sort_order: number;
          updated_at: string;
          value: NonNullable<Json>;
        };
        SetofOptions: {
          from: "*";
          to: "organization_pack_items";
          isOneToOne: true;
          isSetofReturn: false;
        };
      };
      _pick_assignee: { Args: { p_organization_id: string; p_team_id: string }; Returns: string };
      _render_campaign_component_params: {
        Args: {
          p_campaign_id: string;
          p_component: string;
          p_count: number;
          p_example_values: string[];
          p_organization_id: string;
          p_variable_mapping: Json;
        };
        Returns: Json;
      };
      _render_campaign_recipient_params: {
        Args: {
          p_campaign_id: string;
          p_campaign_recipient_id: string;
          p_component: string;
          p_contact: Omit<
            Database["crm"]["Tables"]["contacts"]["Row"],
            Database["crm"]["Tables"]["contacts"]["ComputedFields"]
          >;
          p_count: number;
          p_organization_id: string;
          p_variable_mapping: Json;
        };
        Returns: Json;
      };
      _resolve_contact_whatsapp_address: {
        Args: { p_contact_id: string; p_organization_id: string };
        Returns: string;
      };
      _score_and_complete_qualification: {
        Args: { p_contact_id: string; p_lead_id: string; p_organization_id: string };
        Returns: undefined;
      };
      _send_internal_whatsapp_alert: {
        Args: {
          p_agent_id: string;
          p_body: string;
          p_organization_id: string;
          p_template_name: string;
        };
        Returns: string;
      };
      _send_nudge: {
        Args: {
          p_state: Omit<
            Database["crm"]["Tables"]["lead_qualification_state"]["Row"],
            Database["crm"]["Tables"]["lead_qualification_state"]["ComputedFields"]
          >;
        };
        Returns: undefined;
      };
      _send_qualification_question: {
        Args: {
          p_contact_id: string;
          p_conversation_address: string;
          p_conversation_id: string;
          p_is_nudge?: boolean;
          p_organization_address: string;
          p_organization_id: string;
          p_question: Omit<
            Database["crm"]["Tables"]["organization_pack_items"]["Row"],
            Database["crm"]["Tables"]["organization_pack_items"]["ComputedFields"]
          >;
          p_service: Database["public"]["Enums"]["service"];
        };
        Returns: undefined;
      };
      _send_trial_slot_offer: {
        Args: { p_lead_id: string; p_organization_id: string };
        Returns: undefined;
      };
      _set_lead_stage: {
        Args: { p_lead_id: string; p_organization_id: string; p_stage_id: string };
        Returns: undefined;
      };
      _template_placeholder_count: { Args: { p_text: string }; Returns: number };
      _upcoming_trial_slots: {
        Args: { p_limit?: number; p_organization_id: string };
        Returns: {
          seats_left: number;
          slot_end: string;
          slot_start: string;
        }[];
      };
      _validate_campaign_variable_mapping: {
        Args: { p_components: Json; p_mapping: Json; p_organization_id: string };
        Returns: undefined;
      };
      _whatsapp_address_has_token: {
        Args: { p_address: string; p_organization_id: string };
        Returns: boolean;
      };
      admin_get_audit_log: {
        Args: {
          p_admin_id: string;
          p_before_id?: number;
          p_limit?: number;
          p_organization_id: string;
        };
        Returns: {
          action: string;
          actor_agent_id: string;
          actor_name: string;
          actor_type: string;
          created_at: string;
          details: Json;
          id: number;
          target_id: string;
          target_name: string;
          target_type: string;
        }[];
      };
      admin_get_tenant_config: {
        Args: { p_admin_id: string; p_organization_id: string };
        Returns: Json;
      };
      admin_upgrade_organization_pack: {
        Args: { p_admin_id: string; p_organization_id: string; p_version: number };
        Returns: number;
      };
      alert_number_health_degraded: {
        Args: {
          p_address: string;
          p_current: string;
          p_issue: string;
          p_organization_id: string;
          p_previous?: string;
        };
        Returns: undefined;
      };
      alert_template_category_flagged: {
        Args: {
          p_details?: Json;
          p_language: string;
          p_organization_id: string;
          p_reason: string;
          p_template_name: string;
        };
        Returns: undefined;
      };
      apply_default_pack: { Args: { p_organization_id: string }; Returns: undefined };
      apply_pack: {
        Args: { p_organization_id: string; p_pack_key: string; p_version: number };
        Returns: undefined;
      };
      approve_campaign: { Args: { p_campaign_id: string }; Returns: undefined };
      archive_custom_field: {
        Args: { p_archived?: boolean; p_field_id: string };
        Returns: undefined;
      };
      assert_can_edit_role: {
        Args: { p_role_id: string };
        Returns: {
          created_at: string;
          description: string | null;
          id: string;
          is_locked: boolean;
          is_preset: boolean;
          key: string;
          lead_scope: string;
          name: string;
          organization_id: string;
          sort_order: number;
          tier: Database["public"]["Enums"]["role"];
          updated_at: string;
        };
        SetofOptions: {
          from: "*";
          to: "roles";
          isOneToOne: true;
          isSetofReturn: false;
        };
      };
      assert_can_manage_member: {
        Args: { p_agent_id: string };
        Returns: Database["public"]["Tables"]["agents"]["Row"];
        SetofOptions: {
          from: "*";
          to: "agents";
          isOneToOne: true;
          isSetofReturn: false;
        };
      };
      assert_can_read_settings: { Args: { p_organization_id: string }; Returns: string };
      assign_conversation: {
        Args: { p_agent_id: string; p_conversation_id: string };
        Returns: undefined;
      };
      assign_lead: { Args: { p_agent_id: string; p_lead_id: string }; Returns: undefined };
      bulk_set_lead_stage: {
        Args: { p_lead_ids: string[]; p_stage_id: string };
        Returns: undefined;
      };
      caller_agent: {
        Args: { p_organization_id: string };
        Returns: Database["public"]["Tables"]["agents"]["Row"];
        SetofOptions: {
          from: "*";
          to: "agents";
          isOneToOne: true;
          isSetofReturn: false;
        };
      };
      cancel_campaign: { Args: { p_campaign_id: string }; Returns: undefined };
      cancel_organization_deletion: { Args: { p_organization_id: string }; Returns: undefined };
      cancel_trial_booking: { Args: { p_id: string }; Returns: undefined };
      claim_outbox_event: {
        Args: { p_id: string };
        Returns: {
          attempts: number;
          ctwa_clid: string;
          currency: string;
          event_name: string;
          event_time: string;
          id: string;
          lead_id: string;
          organization_address: string;
          organization_id: string;
          value: number;
        }[];
      };
      claim_webhook_event: {
        Args: { p_id: string };
        Returns: {
          attempts: number;
          raw_body: string;
        }[];
      };
      clean_custom_fields: { Args: { p_values: Json }; Returns: Json };
      clear_organization_feature: {
        Args: { p_feature_key: string; p_organization_id: string };
        Returns: undefined;
      };
      complete_task: { Args: { p_completed?: boolean; p_id: string }; Returns: undefined };
      count_recent_marketing_sends: {
        Args: {
          p_conversation_address: string;
          p_organization_address: string;
          p_organization_id: string;
          p_period_days: number;
        };
        Returns: number;
      };
      create_campaign: {
        Args: {
          p_name: string;
          p_organization_address: string;
          p_organization_id: string;
          p_segment_id: string;
          p_template_language: string;
          p_template_name: string;
          p_variable_mapping?: Json;
        };
        Returns: string;
      };
      create_canned_reply: {
        Args: { p_content: string; p_name: string; p_organization_id: string };
        Returns: string;
      };
      create_custom_field: {
        Args: {
          p_entity: string;
          p_key: string;
          p_label: Json;
          p_options?: Json;
          p_organization_id: string;
          p_required?: boolean;
          p_type: string;
        };
        Returns: string;
      };
      create_followup_segment: {
        Args: { p_bucket: string; p_campaign_id: string; p_name?: string };
        Returns: string;
      };
      create_lead_drop_reason: {
        Args: { p_name: string; p_organization_id: string };
        Returns: string;
      };
      create_lead_note: { Args: { p_body: string; p_lead_id: string }; Returns: string };
      create_lead_quality: { Args: { p_name: string; p_organization_id: string }; Returns: string };
      create_lead_stage: { Args: { p_name: string; p_organization_id: string }; Returns: string };
      create_preset_roles: { Args: { p_organization_id: string }; Returns: undefined };
      create_segment: {
        Args: { p_criteria?: Json; p_name: string; p_organization_id: string; p_type: string };
        Returns: string;
      };
      create_tag: { Args: { p_name: string; p_organization_id: string }; Returns: string };
      create_task: {
        Args: { p_assigned_to?: string; p_due_at: string; p_lead_id: string; p_title: string };
        Returns: string;
      };
      create_team: { Args: { p_name: string; p_organization_id: string }; Returns: string };
      current_disclaimer: {
        Args: { p_kind: string; p_locale: string; p_organization_id: string };
        Returns: {
          source: string;
          text: string;
          version: number;
        }[];
      };
      custom_field_definition: {
        Args: { p_entity: string; p_key: string; p_organization_id: string };
        Returns: Json;
      };
      custom_field_matches: { Args: { p_condition: Json; p_values: Json }; Returns: boolean };
      custom_field_value_error: {
        Args: { p_def: Json; p_old?: Json; p_value: Json };
        Returns: string;
      };
      deactivate_member: { Args: { p_agent_id: string }; Returns: undefined };
      default_role_key: { Args: { p_tier: Database["public"]["Enums"]["role"] }; Returns: string };
      delete_assignment_rule: { Args: { p_id: string }; Returns: undefined };
      delete_campaign: { Args: { p_campaign_id: string }; Returns: undefined };
      delete_canned_reply: { Args: { p_id: string }; Returns: undefined };
      delete_event_mapping: { Args: { p_id: string }; Returns: undefined };
      delete_lead_drop_reason: { Args: { p_id: string }; Returns: undefined };
      delete_lead_note: { Args: { p_id: string }; Returns: undefined };
      delete_lead_quality: { Args: { p_id: string }; Returns: undefined };
      delete_lead_stage: { Args: { p_id: string }; Returns: undefined };
      delete_qualification_question_score: { Args: { p_id: string }; Returns: undefined };
      delete_score_threshold: { Args: { p_id: string }; Returns: undefined };
      delete_segment: { Args: { p_segment_id: string }; Returns: undefined };
      delete_tag: { Args: { p_tag_id: string }; Returns: undefined };
      delete_task: { Args: { p_id: string }; Returns: undefined };
      delete_team: { Args: { p_team_id: string }; Returns: undefined };
      deletion_grace_period: { Args: Record<PropertyKey, never>; Returns: string };
      disclaimer_text_error: { Args: { p_kind: string; p_text: string }; Returns: string };
      ensure_default_team: { Args: { p_organization_id: string }; Returns: string };
      estimate_campaign_cost: {
        Args: { p_campaign_id: string };
        Returns: {
          audience_count: number;
          currency: string;
          estimated_total: number;
          opted_in_count: number;
          rate: number;
        }[];
      };
      estimate_campaign_tier_headroom: {
        Args: { p_campaign_id: string };
        Returns: {
          audience_count: number;
          messaging_limit_tier: string;
          tier_cap: number;
        }[];
      };
      export_campaign_recipients: {
        Args: { p_bucket?: string; p_campaign_id: string };
        Returns: {
          assigned_to: string;
          assigned_to_name: string;
          contact_id: string;
          delivered_at: string;
          display_name: string;
          error_code: number;
          failed_at: string;
          failure_group: string;
          first_click_at: string;
          opted_out_at: string;
          phone: string;
          read_at: string;
          recipient_id: string;
          recipient_status: string;
          replied_at: string;
          sent_at: string;
          skip_reason: string;
          stage_moved_at: string;
        }[];
      };
      export_contacts: {
        Args: { p_from?: string; p_organization_id: string; p_to?: string };
        Returns: {
          address: string;
          consent_status: string;
          contact_id: string;
          created_at: string;
          deal_value: number;
          display_name: string;
          lead_stage: string;
          lead_status: string;
          service: Database["public"]["Enums"]["service"];
          tags: string;
        }[];
      };
      field_definition_error: { Args: { p_def: Json }; Returns: string };
      filter_contacts: {
        Args: {
          p_conditions?: Json;
          p_limit?: number;
          p_offset?: number;
          p_organization_id: string;
        };
        Returns: {
          created_at: string;
          custom_fields: NonNullable<Json>;
          display_name: string | null;
          first_touch_at: string | null;
          first_touch_referral: Json | null;
          id: string;
          last_touch_at: string | null;
          last_touch_referral: Json | null;
          locale: string | null;
          organization_id: string;
          updated_at: string;
          welcome_sent_at: string | null;
        }[];
        SetofOptions: {
          from: "*";
          to: "contacts";
          isOneToOne: false;
          isSetofReturn: true;
        };
      };
      find_or_create_lead: {
        Args: { p_contact_id: string; p_organization_id: string; p_source: string };
        Returns: string;
      };
      format_custom_field: {
        Args: {
          p_entity: string;
          p_key: string;
          p_locale?: string;
          p_organization_id: string;
          p_value: Json;
        };
        Returns: string;
      };
      generate_slug: { Args: { p_name: string }; Returns: string };
      get_audit_log: {
        Args: {
          p_actor?: string;
          p_area?: string;
          p_before_id?: number;
          p_from?: string;
          p_limit?: number;
          p_organization_id: string;
          p_to?: string;
        };
        Returns: {
          action: string;
          actor_agent_id: string;
          actor_name: string;
          actor_type: string;
          created_at: string;
          details: Json;
          id: number;
          target_id: string;
          target_name: string;
          target_type: string;
        }[];
      };
      get_campaign_analytics: {
        Args: { p_campaign_id: string };
        Returns: {
          actual_cost: number;
          audience: number;
          billable: number;
          billable_by_category: Json;
          clicked: number;
          currency: string;
          delivered: number;
          estimated_cost: number;
          failed: number;
          failures: Json;
          opted_out: number;
          pending: number;
          pricing_known: number;
          read: number;
          replied: number;
          scope: string;
          sent: number;
          skipped: number;
          stage_moved: number;
        }[];
      };
      get_campaign_progress: {
        Args: { p_campaign_id: string };
        Returns: {
          delivered: number;
          failed: number;
          pending: number;
          queued: number;
          read: number;
          sent: number;
          skipped: number;
          total: number;
        }[];
      };
      get_consent_status: {
        Args: {
          p_address: string;
          p_organization_address: string;
          p_organization_id: string;
          p_service: Database["public"]["Enums"]["service"];
        };
        Returns: string;
      };
      get_disclaimers: {
        Args: { p_organization_id: string };
        Returns: {
          kind: string;
          locale: string;
          source: string;
          text: string;
          version: number;
        }[];
      };
      get_features: {
        Args: { p_organization_id: string };
        Returns: {
          category: string;
          description: string;
          enabled: boolean;
          key: string;
          label: string;
          override_expires_at: string;
          override_reason: string;
          source: string;
          unlocks_at_tier: string;
        }[];
      };
      get_hidden_addresses: {
        Args: Record<PropertyKey, never>;
        Returns: {
          address: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
        }[];
      };
      get_lead_history: {
        Args: { p_lead_id: string };
        Returns: {
          action: string;
          actor_agent_id: string;
          actor_name: string;
          actor_type: string;
          created_at: string;
          details: Json;
          id: number;
        }[];
      };
      get_link_click_stats: {
        Args: { p_campaign_id: string };
        Returns: {
          campaign_recipient_id: string;
          contact_id: string;
          total_clicks: number;
          unique_human_clicks: number;
        }[];
      };
      get_my_invitation_roles: {
        Args: Record<PropertyKey, never>;
        Returns: {
          invitation_id: string;
          role_key: string;
          role_name: string;
        }[];
      };
      get_my_organization_statuses: {
        Args: Record<PropertyKey, never>;
        Returns: {
          can_cancel_deletion: boolean;
          name: string;
          organization_id: string;
          purge_after: string;
          status: string;
          suspended_reason: string;
        }[];
      };
      get_permitted_orgs: { Args: { p_permission: string }; Returns: string[] };
      get_platform_audit_log: {
        Args: { p_before_id?: number; p_limit?: number };
        Returns: {
          action: string;
          actor_email: string;
          created_at: string;
          details: Json;
          id: number;
          target_id: string;
          target_type: string;
        }[];
      };
      get_segment_contacts: {
        Args: { p_limit?: number; p_offset?: number; p_segment_id: string };
        Returns: {
          created_at: string;
          custom_fields: NonNullable<Json>;
          display_name: string | null;
          first_touch_at: string | null;
          first_touch_referral: Json | null;
          id: string;
          last_touch_at: string | null;
          last_touch_referral: Json | null;
          locale: string | null;
          organization_id: string;
          updated_at: string;
          welcome_sent_at: string | null;
        }[];
        SetofOptions: {
          from: "*";
          to: "contacts";
          isOneToOne: false;
          isSetofReturn: true;
        };
      };
      get_setting: {
        Args: { p_agent_id?: string; p_key: string; p_organization_id: string };
        Returns: Json;
      };
      get_settings: {
        Args: { p_organization_id: string };
        Returns: {
          can_edit: boolean;
          category: string;
          description: string;
          is_locked: boolean;
          key: string;
          label: string;
          schema: Json;
          scopes: string[];
          sort_order: number;
          source: string;
          team_conflict: boolean;
          tenant_value: Json;
          value: Json;
        }[];
      };
      get_support_access: {
        Args: { p_organization_id?: string };
        Returns: {
          active: boolean;
          admin_email: string;
          admin_id: string;
          expires_at: string;
          granted_at: string;
          id: string;
          organization_id: string;
          organization_name: string;
          reason: string;
          revoked_at: string;
        }[];
      };
      get_whatsapp_access_token: {
        Args: { p_address: string; p_organization_id: string };
        Returns: string;
      };
      grant_platform_admin: { Args: { p_email: string; p_granted_by: string }; Returns: undefined };
      grant_support_access: {
        Args: { p_admin_id: string; p_hours?: number; p_organization_id: string; p_reason: string };
        Returns: string;
      };
      handle_whatsapp_credentials_missing: {
        Args: { p_address: string; p_message_id?: string; p_organization_id: string };
        Returns: undefined;
      };
      has_active_support_access: {
        Args: { p_admin_id: string; p_organization_id: string };
        Returns: boolean;
      };
      has_feature: { Args: { p_feature_key: string; p_organization_id: string }; Returns: boolean };
      has_permission: {
        Args: { p_organization_id: string; p_permission: string };
        Returns: boolean;
      };
      invite_member: {
        Args: { p_email: string; p_organization_id: string; p_role_key: string };
        Returns: string;
      };
      is_platform_admin: { Args: { p_user_id?: string }; Returns: boolean };
      list_campaign_dead_letters: {
        Args: { p_campaign_id: string };
        Returns: {
          contact_id: string;
          display_name: string;
          error_category: string;
          skip_reason: string;
          status: string;
        }[];
      };
      list_campaign_recipients: {
        Args: { p_after?: string; p_bucket?: string; p_campaign_id: string; p_limit?: number };
        Returns: {
          assigned_to: string;
          assigned_to_name: string;
          contact_id: string;
          delivered_at: string;
          display_name: string;
          error_code: number;
          failed_at: string;
          failure_group: string;
          first_click_at: string;
          opted_out_at: string;
          phone: string;
          read_at: string;
          recipient_id: string;
          recipient_status: string;
          replied_at: string;
          sent_at: string;
          skip_reason: string;
          stage_moved_at: string;
        }[];
      };
      list_campaigns_for_results: {
        Args: { p_organization_id: string };
        Returns: {
          created_at: string;
          id: string;
          name: string;
          scheduled_at: string;
          scope: string;
          status: string;
        }[];
      };
      list_platform_admins: {
        Args: Record<PropertyKey, never>;
        Returns: {
          email: string;
          granted_at: string;
          granted_by: string;
          granted_by_email: string;
          user_id: string;
        }[];
      };
      list_tenants: {
        Args: { p_search?: string };
        Returns: {
          created_at: string;
          latest_pack_version: number;
          name: string;
          organization_id: string;
          pack_key: string;
          pack_version: number;
          seats_cap: number;
          seats_used: number;
          slug: string;
          status: string;
          tier_id: string;
          tier_name: string;
        }[];
      };
      list_upcoming_trial_slots: {
        Args: { p_organization_id: string };
        Returns: {
          seats_left: number;
          slot_end: string;
          slot_start: string;
        }[];
      };
      mark_all_notifications_read: { Args: { p_organization_id: string }; Returns: undefined };
      mark_notification_read: { Args: { p_id: string }; Returns: undefined };
      mark_outbox_event_failed: { Args: { p_error: string; p_id: string }; Returns: undefined };
      mark_outbox_event_sent: {
        Args: { p_id: string; p_meta_event_id?: string };
        Returns: undefined;
      };
      merge_contacts: {
        Args: { p_primary_contact_id: string; p_secondary_contact_id: string };
        Returns: undefined;
      };
      my_permissions: { Args: { p_organization_id: string }; Returns: string[] };
      needs_mfa_step_up: { Args: { p_organization_id: string }; Returns: boolean };
      pack_items: {
        Args: { p_definition: Json };
        Returns: {
          item_key: string;
          kind: string;
          sort_order: number;
          value: Json;
        }[];
      };
      pause_campaign: { Args: { p_campaign_id: string }; Returns: undefined };
      preview_segment_count: {
        Args: { p_criteria?: Json; p_organization_id: string };
        Returns: {
          opted_in_count: number;
          total_count: number;
        }[];
      };
      purge_organizations: { Args: Record<PropertyKey, never>; Returns: number };
      purge_webhook_events: { Args: Record<PropertyKey, never>; Returns: undefined };
      reactivate_organization: { Args: { p_organization_id: string }; Returns: undefined };
      record_consent_event: {
        Args: {
          p_address: string;
          p_keyword_matched?: string;
          p_note?: string;
          p_organization_address: string;
          p_organization_id: string;
          p_service: Database["public"]["Enums"]["service"];
          p_source: string;
          p_status: string;
        };
        Returns: undefined;
      };
      record_import_attestation: {
        Args: { p_marked_opted_in_count: number; p_organization_id: string; p_row_count: number };
        Returns: undefined;
      };
      record_link_click: {
        Args: { p_ip_hash: string; p_is_bot: boolean; p_token: string; p_user_agent: string };
        Returns: string;
      };
      refresh_segment: { Args: { p_segment_id: string }; Returns: undefined };
      reject_campaign: { Args: { p_campaign_id: string; p_reason: string }; Returns: undefined };
      rename_tag: { Args: { p_name: string; p_tag_id: string }; Returns: undefined };
      rename_team: { Args: { p_name: string; p_team_id: string }; Returns: undefined };
      render_with_disclaimer: {
        Args: {
          p_content_type: string;
          p_locale?: string;
          p_organization_id: string;
          p_text: string;
        };
        Returns: {
          attached: boolean;
          disclaimer_kind: string;
          disclaimer_locale: string;
          disclaimer_version: number;
          text: string;
        }[];
      };
      replay_outbox_event: { Args: { p_id: string }; Returns: undefined };
      replay_webhook_event: { Args: { p_id: string }; Returns: undefined };
      report_rep_leaderboard: {
        Args: { p_from?: string; p_organization_id: string; p_to?: string };
        Returns: {
          agent_id: string;
          avg_response_minutes: number;
          breached_count: number;
          deal_value_won: number;
          leads_assigned: number;
          leads_converted: number;
        }[];
      };
      report_response_times: {
        Args: { p_from?: string; p_organization_id: string; p_to?: string };
        Returns: {
          assigned_count: number;
          avg_response_minutes: number;
          breached_count: number;
          responded_count: number;
        }[];
      };
      report_source_performance: {
        Args: { p_from?: string; p_organization_id: string; p_to?: string };
        Returns: {
          ad_source_id: string;
          converted_count: number;
          dropped_count: number;
          lead_count: number;
          qualified_count: number;
          source: string;
          total_deal_value: number;
        }[];
      };
      report_status_funnel: {
        Args: { p_from?: string; p_organization_id: string; p_to?: string };
        Returns: {
          lead_count: number;
          status: string;
        }[];
      };
      request_organization_deletion: { Args: { p_organization_id: string }; Returns: string };
      require_feature: {
        Args: { p_feature_key: string; p_organization_id: string };
        Returns: undefined;
      };
      require_permission: {
        Args: { p_organization_id: string; p_permission: string };
        Returns: undefined;
      };
      require_platform_admin: { Args: { p_admin_id: string }; Returns: undefined };
      reschedule_trial_booking: {
        Args: { p_lead_id: string; p_slot_start: string };
        Returns: string;
      };
      reset_pack_item: { Args: { p_item_id: string }; Returns: undefined };
      reset_role_permissions: { Args: { p_role_id: string }; Returns: undefined };
      reset_setting: {
        Args: { p_key: string; p_organization_id: string; p_scope?: string; p_target?: string };
        Returns: undefined;
      };
      resolve_lead_scope: { Args: { p_organization_id: string }; Returns: string };
      resolve_setting: {
        Args: { p_agent_id?: string; p_key: string; p_organization_id: string };
        Returns: {
          source: string;
          team_conflict: boolean;
          value: Json;
        }[];
      };
      resume_campaign: { Args: { p_campaign_id: string }; Returns: undefined };
      revoke_invitation: { Args: { p_invitation_id: string }; Returns: undefined };
      revoke_platform_admin: {
        Args: { p_revoked_by: string; p_user_id: string };
        Returns: undefined;
      };
      revoke_support_access: {
        Args: { p_admin_id: string; p_grant_id: string };
        Returns: undefined;
      };
      schedule_campaign: {
        Args: { p_campaign_id: string; p_local_date: string; p_local_time: string };
        Returns: undefined;
      };
      seed_default_event_mapping: { Args: { p_organization_id: string }; Returns: undefined };
      seed_internal_lead_alert_template: {
        Args: { p_organization_id: string };
        Returns: undefined;
      };
      seed_lead_catalogs: { Args: { p_organization_id: string }; Returns: undefined };
      seed_qualification_scoring: { Args: { p_organization_id: string }; Returns: undefined };
      seed_task_reminder_template: { Args: { p_organization_id: string }; Returns: undefined };
      seed_trial_reminder_template: { Args: { p_organization_id: string }; Returns: undefined };
      send_test_campaign_message: { Args: { p_campaign_id: string }; Returns: string };
      set_assignment_rule: {
        Args: {
          p_match_campaign_ref: string;
          p_match_language: string;
          p_match_source: string;
          p_organization_id: string;
          p_sort_order?: number;
          p_team_id: string;
        };
        Returns: string;
      };
      set_contact_consent: {
        Args: {
          p_address: string;
          p_note?: string;
          p_organization_address: string;
          p_organization_id: string;
          p_service: Database["public"]["Enums"]["service"];
          p_source?: string;
          p_status: string;
        };
        Returns: undefined;
      };
      set_contact_fields: { Args: { p_contact_id: string; p_values: Json }; Returns: Json };
      set_contact_tag: {
        Args: { p_contact_id: string; p_tag_id: string; p_tagged: boolean };
        Returns: undefined;
      };
      set_conversation_tag: {
        Args: { p_conversation_id: string; p_tag_id: string; p_tagged: boolean };
        Returns: undefined;
      };
      set_disclaimer: {
        Args: { p_kind: string; p_locale: string; p_organization_id: string; p_text: string };
        Returns: number;
      };
      set_event_mapping: {
        Args: {
          p_meta_event_name: string;
          p_organization_id: string;
          p_trigger_type: string;
          p_trigger_value: string;
        };
        Returns: string;
      };
      set_feature_kill_switch: {
        Args: { p_enabled: boolean; p_feature_key: string };
        Returns: undefined;
      };
      set_lead_deal_value: { Args: { p_lead_id: string; p_value: number }; Returns: undefined };
      set_lead_fields: { Args: { p_lead_id: string; p_values: Json }; Returns: Json };
      set_lead_quality: { Args: { p_lead_id: string; p_quality_id: string }; Returns: undefined };
      set_lead_stage: { Args: { p_lead_id: string; p_stage_id: string }; Returns: undefined };
      set_lead_status: {
        Args: { p_drop_reason_id?: string; p_lead_id: string; p_status: string };
        Returns: undefined;
      };
      set_member_address_access: {
        Args: {
          p_address: string;
          p_agent_id: string;
          p_allowed: boolean;
          p_service: Database["public"]["Enums"]["service"];
        };
        Returns: undefined;
      };
      set_member_lead_scope: {
        Args: { p_agent_id: string; p_lead_scope: string };
        Returns: undefined;
      };
      set_member_permission_override: {
        Args: { p_agent_id: string; p_granted: boolean; p_permission: string };
        Returns: undefined;
      };
      set_member_role: { Args: { p_agent_id: string; p_role_key: string }; Returns: undefined };
      set_my_whatsapp_address: {
        Args: { p_address: string; p_organization_id: string };
        Returns: undefined;
      };
      set_organization_feature: {
        Args: {
          p_enabled: boolean;
          p_expires_at?: string;
          p_feature_key: string;
          p_organization_id: string;
          p_reason?: string;
        };
        Returns: undefined;
      };
      set_organization_tier: {
        Args: { p_admin_id: string; p_organization_id: string; p_tier_id: string };
        Returns: undefined;
      };
      set_qualification_question_score: {
        Args: {
          p_answer_value: string;
          p_field_key: string;
          p_organization_id: string;
          p_points: number;
        };
        Returns: string;
      };
      set_require_mfa_for_admins: {
        Args: { p_organization_id: string; p_required: boolean };
        Returns: undefined;
      };
      set_role_permission: {
        Args: { p_enabled: boolean; p_permission: string; p_role_id: string };
        Returns: undefined;
      };
      set_score_threshold: {
        Args: {
          p_min_score: number;
          p_organization_id: string;
          p_quality_id: string;
          p_status: string;
        };
        Returns: string;
      };
      set_setting: {
        Args: {
          p_key: string;
          p_organization_id: string;
          p_scope?: string;
          p_target?: string;
          p_value: Json;
        };
        Returns: undefined;
      };
      set_stage_required_fields: {
        Args: { p_field_ids: string[]; p_stage_id: string };
        Returns: undefined;
      };
      set_tag_color: { Args: { p_color: string; p_tag_id: string }; Returns: undefined };
      set_team_manager: { Args: { p_agent_id: string; p_team_id: string }; Returns: undefined };
      set_team_member: {
        Args: { p_agent_id: string; p_member: boolean; p_team_id: string };
        Returns: undefined;
      };
      set_team_member_availability: {
        Args: { p_agent_id: string; p_available: boolean; p_team_id: string };
        Returns: undefined;
      };
      set_team_member_weight: {
        Args: { p_agent_id: string; p_team_id: string; p_weight: number };
        Returns: undefined;
      };
      set_whatsapp_access_token: {
        Args: { p_access_token: string; p_address: string; p_organization_id: string };
        Returns: undefined;
      };
      setting_target: {
        Args: { p_key: string; p_organization_id: string; p_scope: string; p_target: string };
        Returns: Record<string, unknown>;
      };
      submit_campaign_for_approval: { Args: { p_campaign_id: string }; Returns: undefined };
      suspend_organization: {
        Args: { p_organization_id: string; p_reason?: string };
        Returns: undefined;
      };
      sweep_campaign_fan_out: { Args: Record<PropertyKey, never>; Returns: undefined };
      sweep_lead_reassignment: { Args: Record<PropertyKey, never>; Returns: undefined };
      sweep_qualification_nudges: { Args: Record<PropertyKey, never>; Returns: undefined };
      sweep_speed_to_lead_escalation: { Args: Record<PropertyKey, never>; Returns: undefined };
      sweep_task_reminders: { Args: Record<PropertyKey, never>; Returns: undefined };
      sweep_trial_reminders: { Args: Record<PropertyKey, never>; Returns: undefined };
      tier_rank: { Args: { tier: Database["public"]["Enums"]["role"] }; Returns: number };
      try_consume_send_token: {
        Args: {
          p_capacity: number;
          p_cost?: number;
          p_organization_address: string;
          p_organization_id: string;
          p_refill_per_second: number;
          p_service: Database["public"]["Enums"]["service"];
        };
        Returns: boolean;
      };
      unassign_conversation: { Args: { p_conversation_id: string }; Returns: undefined };
      unassign_lead: { Args: { p_lead_id: string }; Returns: undefined };
      unschedule_campaign: { Args: { p_campaign_id: string }; Returns: undefined };
      update_assignment_rule: {
        Args: {
          p_id: string;
          p_is_active: boolean;
          p_match_campaign_ref: string;
          p_match_language: string;
          p_match_source: string;
          p_sort_order: number;
          p_team_id: string;
        };
        Returns: undefined;
      };
      update_campaign: {
        Args: {
          p_campaign_id: string;
          p_name: string;
          p_segment_id: string;
          p_variable_mapping: Json;
        };
        Returns: undefined;
      };
      update_canned_reply: {
        Args: { p_content: string; p_id: string; p_name: string };
        Returns: undefined;
      };
      update_custom_field: {
        Args: { p_field_id: string; p_label: Json; p_options: Json; p_required: boolean };
        Returns: undefined;
      };
      update_lead_drop_reason: {
        Args: { p_id: string; p_name: string; p_sort_order: number };
        Returns: undefined;
      };
      update_lead_note: { Args: { p_body: string; p_id: string }; Returns: undefined };
      update_lead_quality: {
        Args: { p_id: string; p_name: string; p_sort_order: number };
        Returns: undefined;
      };
      update_lead_stage: {
        Args: { p_id: string; p_name: string; p_sort_order: number };
        Returns: undefined;
      };
      update_segment: {
        Args: { p_criteria: Json; p_name: string; p_segment_id: string };
        Returns: undefined;
      };
      update_task: {
        Args: { p_assigned_to: string; p_due_at: string; p_id: string; p_title: string };
        Returns: undefined;
      };
      upgrade_organization_pack: {
        Args: { p_organization_id: string; p_version?: number };
        Returns: number;
      };
      validate_setting_value: {
        Args: { p_path?: string; p_schema: Json; p_value: Json };
        Returns: string;
      };
      write_audit: {
        Args: {
          p_action: string;
          p_details?: Json;
          p_organization_id: string;
          p_target_id?: string;
          p_target_type?: string;
        };
        Returns: undefined;
      };
      write_platform_audit: {
        Args: {
          p_action: string;
          p_admin_id: string;
          p_details?: Json;
          p_target_id?: string;
          p_target_type?: string;
        };
        Returns: undefined;
      };
    };
    Enums: {
      [_ in never]: never;
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  public: {
    Tables: {
      agents: {
        Row: {
          created_at: string;
          deleted_at: string | null;
          extra: Json | null;
          id: string;
          name: string;
          organization_id: string;
          picture: string | null;
          role: Database["public"]["Enums"]["role"];
          updated_at: string;
          user_id: string | null;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          deleted_at?: string | null;
          extra?: Json | null;
          id?: string;
          name: string;
          organization_id: string;
          picture?: string | null;
          role?: Database["public"]["Enums"]["role"];
          updated_at?: string;
          user_id?: string | null;
        };
        Update: {
          created_at?: string;
          deleted_at?: string | null;
          extra?: Json | null;
          id?: string;
          name?: string;
          organization_id?: string;
          picture?: string | null;
          role?: Database["public"]["Enums"]["role"];
          updated_at?: string;
          user_id?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "agents_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      api_keys: {
        Row: {
          created_at: string;
          id: string;
          key: string;
          name: string;
          organization_id: string;
          role: Database["public"]["Enums"]["role"];
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          key: string;
          name: string;
          organization_id: string;
          role?: Database["public"]["Enums"]["role"];
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          key?: string;
          name?: string;
          organization_id?: string;
          role?: Database["public"]["Enums"]["role"];
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "api_keys_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      contacts_addresses: {
        Row: {
          address: string;
          created_at: string;
          extra: Json | null;
          organization_address: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
          status: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          address: string;
          created_at?: string;
          extra?: Json | null;
          organization_address: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
          status?: string;
          updated_at?: string;
        };
        Update: {
          address?: string;
          created_at?: string;
          extra?: Json | null;
          organization_address?: string;
          organization_id?: string;
          service?: Database["public"]["Enums"]["service"];
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "contacts_addresses_organization_address_fkey";
            columns: ["organization_id", "service", "organization_address"];
            isOneToOne: false;
            referencedRelation: "organizations_addresses";
            referencedColumns: ["organization_id", "service", "address"];
          },
          {
            foreignKeyName: "contacts_addresses_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      conversations: {
        Row: {
          address: string;
          created_at: string;
          extra: Json | null;
          id: string;
          last_inbound_at: string | null;
          name: string | null;
          organization_address: string;
          organization_id: string;
          referral: Json | null;
          service: Database["public"]["Enums"]["service"];
          type: string | null;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          address: string;
          created_at?: string;
          extra?: Json | null;
          id?: string;
          last_inbound_at?: string | null;
          name?: string | null;
          organization_address: string;
          organization_id: string;
          referral?: Json | null;
          service: Database["public"]["Enums"]["service"];
          type?: string | null;
          updated_at?: string;
        };
        Update: {
          address?: string;
          created_at?: string;
          extra?: Json | null;
          id?: string;
          last_inbound_at?: string | null;
          name?: string | null;
          organization_address?: string;
          organization_id?: string;
          referral?: Json | null;
          service?: Database["public"]["Enums"]["service"];
          type?: string | null;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "conversations_organization_address_fkey";
            columns: ["organization_id", "service", "organization_address"];
            isOneToOne: false;
            referencedRelation: "organizations_addresses";
            referencedColumns: ["organization_id", "service", "address"];
          },
          {
            foreignKeyName: "conversations_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      conversations_agents: {
        Row: {
          agent_id: string;
          conversation_id: string;
          created_at: string;
          extra: Json | null;
          organization_address: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          agent_id: string;
          conversation_id: string;
          created_at?: string;
          extra?: Json | null;
          organization_address: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
          updated_at?: string;
        };
        Update: {
          agent_id?: string;
          conversation_id?: string;
          created_at?: string;
          extra?: Json | null;
          organization_address?: string;
          organization_id?: string;
          service?: Database["public"]["Enums"]["service"];
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "conversations_agents_agent_id_fkey";
            columns: ["organization_id", "agent_id"];
            isOneToOne: false;
            referencedRelation: "agents";
            referencedColumns: ["organization_id", "id"];
          },
          {
            foreignKeyName: "conversations_agents_conversation_id_fkey";
            columns: ["organization_id", "conversation_id"];
            isOneToOne: false;
            referencedRelation: "conversations";
            referencedColumns: ["organization_id", "id"];
          },
          {
            foreignKeyName: "conversations_agents_organization_address_fkey";
            columns: ["organization_id", "service", "organization_address"];
            isOneToOne: false;
            referencedRelation: "organizations_addresses";
            referencedColumns: ["organization_id", "service", "address"];
          },
          {
            foreignKeyName: "conversations_agents_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      invitations: {
        Row: {
          created_at: string;
          email: string;
          id: string;
          invited_by: string | null;
          invited_by_email: string | null;
          invited_by_name: string | null;
          organization_id: string;
          organization_name: string | null;
          role: Database["public"]["Enums"]["role"];
          status: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          email: string;
          id?: string;
          invited_by?: string | null;
          invited_by_email?: string | null;
          invited_by_name?: string | null;
          organization_id: string;
          organization_name?: string | null;
          role?: Database["public"]["Enums"]["role"];
          status?: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          email?: string;
          id?: string;
          invited_by?: string | null;
          invited_by_email?: string | null;
          invited_by_name?: string | null;
          organization_id?: string;
          organization_name?: string | null;
          role?: Database["public"]["Enums"]["role"];
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "invitations_invited_by_fkey";
            columns: ["invited_by"];
            isOneToOne: false;
            referencedRelation: "agents";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "invitations_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      logs: {
        Row: {
          category: string;
          created_at: string;
          id: string;
          level: Database["public"]["Enums"]["log_level"];
          message: string;
          metadata: Json | null;
          organization_address: string | null;
          organization_id: string;
          service: Database["public"]["Enums"]["service"] | null;
        };
        ComputedFields: never;
        Insert: {
          category: string;
          created_at?: string;
          id?: string;
          level: Database["public"]["Enums"]["log_level"];
          message: string;
          metadata?: Json | null;
          organization_address?: string | null;
          organization_id: string;
          service?: Database["public"]["Enums"]["service"] | null;
        };
        Update: {
          category?: string;
          created_at?: string;
          id?: string;
          level?: Database["public"]["Enums"]["log_level"];
          message?: string;
          metadata?: Json | null;
          organization_address?: string | null;
          organization_id?: string;
          service?: Database["public"]["Enums"]["service"] | null;
        };
        Relationships: [
          {
            foreignKeyName: "logs_organization_address_fkey";
            columns: ["organization_id", "service", "organization_address"];
            isOneToOne: false;
            referencedRelation: "organizations_addresses";
            referencedColumns: ["organization_id", "service", "address"];
          },
          {
            foreignKeyName: "logs_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      messages: {
        Row: {
          agent_id: string | null;
          content: NonNullable<Json>;
          conversation_address: string | null;
          conversation_id: string;
          created_at: string;
          external_id: string | null;
          id: string;
          organization_address: string;
          organization_id: string;
          sender_address: string | null;
          service: Database["public"]["Enums"]["service"];
          status: NonNullable<Json>;
          thread_id: string | null;
          timestamp: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          agent_id?: string | null;
          content: NonNullable<Json>;
          conversation_address?: string | null;
          conversation_id: string;
          created_at?: string;
          external_id?: string | null;
          id?: string;
          organization_address: string;
          organization_id: string;
          sender_address?: string | null;
          service: Database["public"]["Enums"]["service"];
          status?: NonNullable<Json>;
          thread_id?: string | null;
          timestamp?: string;
          updated_at?: string;
        };
        Update: {
          agent_id?: string | null;
          content?: NonNullable<Json>;
          conversation_address?: string | null;
          conversation_id?: string;
          created_at?: string;
          external_id?: string | null;
          id?: string;
          organization_address?: string;
          organization_id?: string;
          sender_address?: string | null;
          service?: Database["public"]["Enums"]["service"];
          status?: NonNullable<Json>;
          thread_id?: string | null;
          timestamp?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "messages_agent_id_fkey";
            columns: ["agent_id"];
            isOneToOne: false;
            referencedRelation: "agents";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "messages_conversation_id_fkey";
            columns: ["conversation_id"];
            isOneToOne: false;
            referencedRelation: "conversations";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "messages_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      onboarding_tokens: {
        Row: {
          callback_url: string | null;
          created_at: string;
          expires_at: string;
          id: string;
          name: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
          status: string;
          used_at: string | null;
          verify_token: string | null;
        };
        ComputedFields: never;
        Insert: {
          callback_url?: string | null;
          created_at?: string;
          expires_at: string;
          id?: string;
          name: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
          status?: string;
          used_at?: string | null;
          verify_token?: string | null;
        };
        Update: {
          callback_url?: string | null;
          created_at?: string;
          expires_at?: string;
          id?: string;
          name?: string;
          organization_id?: string;
          service?: Database["public"]["Enums"]["service"];
          status?: string;
          used_at?: string | null;
          verify_token?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "onboarding_tokens_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      organizations: {
        Row: {
          created_at: string;
          extra: Json | null;
          id: string;
          name: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          extra?: Json | null;
          id?: string;
          name: string;
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          extra?: Json | null;
          id?: string;
          name?: string;
          updated_at?: string;
        };
        Relationships: [];
      };
      organizations_addresses: {
        Row: {
          address: string;
          agent_id: string | null;
          created_at: string;
          extra: Json | null;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
          status: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          address: string;
          agent_id?: string | null;
          created_at?: string;
          extra?: Json | null;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
          status?: string;
          updated_at?: string;
        };
        Update: {
          address?: string;
          agent_id?: string | null;
          created_at?: string;
          extra?: Json | null;
          organization_id?: string;
          service?: Database["public"]["Enums"]["service"];
          status?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "organizations_addresses_agent_id_fkey";
            columns: ["agent_id"];
            isOneToOne: false;
            referencedRelation: "agents";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "organizations_addresses_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
      webhooks: {
        Row: {
          created_at: string;
          id: string;
          operations: Database["public"]["Enums"]["webhook_operation"][];
          organization_id: string;
          table_name: Database["public"]["Enums"]["webhook_table"];
          token: string | null;
          updated_at: string;
          url: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id?: string;
          operations: Database["public"]["Enums"]["webhook_operation"][];
          organization_id: string;
          table_name: Database["public"]["Enums"]["webhook_table"];
          token?: string | null;
          updated_at?: string;
          url: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          operations?: Database["public"]["Enums"]["webhook_operation"][];
          organization_id?: string;
          table_name?: Database["public"]["Enums"]["webhook_table"];
          token?: string | null;
          updated_at?: string;
          url?: string;
        };
        Relationships: [
          {
            foreignKeyName: "webhooks_organization_id_fkey";
            columns: ["organization_id"];
            isOneToOne: false;
            referencedRelation: "organizations";
            referencedColumns: ["id"];
          },
        ];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      accept_invitation: { Args: { invitation_id: string }; Returns: string };
      agent_identity_and_role_unchanged: {
        Args: {
          p_id: string;
          p_organization_id: string;
          p_role: Database["public"]["Enums"]["role"];
          p_user_id: string;
        };
        Returns: boolean;
      };
      agent_identity_unchanged: {
        Args: { p_id: string; p_organization_id: string; p_user_id: string };
        Returns: boolean;
      };
      apply_message_statuses: { Args: { p_statuses: Json }; Returns: string[] };
      get_authorized_orgs: {
        Args: { role?: Database["public"]["Enums"]["role"] };
        Returns: string[];
      };
      get_own_agents: { Args: Record<PropertyKey, never>; Returns: string[] };
      get_participant_conversations: { Args: Record<PropertyKey, never>; Returns: string[] };
      get_restricted_conversations: { Args: Record<PropertyKey, never>; Returns: string[] };
      get_visible_addresses: {
        Args: Record<PropertyKey, never>;
        Returns: {
          address: string;
          organization_id: string;
          service: Database["public"]["Enums"]["service"];
        }[];
      };
      init_data: {
        Args: {
          p_limit?: number;
          p_organization_id: string;
          p_per_conversation?: number;
          p_since?: string;
          p_until?: string;
        };
        Returns: Json;
      };
      is_conversation_visible: {
        Args: {
          conv_addr: string;
          conv_id: string;
          conv_org: string;
          conv_service: Database["public"]["Enums"]["service"];
        };
        Returns: boolean;
      };
      is_media_visible: { Args: { object_name: string }; Returns: boolean };
      merge_update_jsonb: { Args: { object: Json; path: string[]; target: Json }; Returns: Json };
      reject_invitation: { Args: { invitation_id: string }; Returns: undefined };
    };
    Enums: {
      log_level: "info" | "warning" | "error";
      role: "owner" | "admin" | "member";
      service: "whatsapp" | "instagram" | "local" | "slack" | "discord" | "teams" | "whatsapp-web";
      webhook_operation: "insert" | "update";
      webhook_table:
        | "messages"
        | "conversations"
        | "organizations_addresses"
        | "contacts_addresses"
        | "logs";
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
  storage: {
    Tables: {
      bucket_lifecycle_states: {
        Row: {
          bucket_id: string;
          claim_id: string | null;
          claim_until: string | null;
          continuation: Json | null;
          failure_count: number;
          generation: string | null;
          last_completed_at: string | null;
          last_error: Json | null;
          last_result: Json | null;
          last_started_at: string | null;
          last_success_at: string | null;
          next_run_at: string | null;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          bucket_id: string;
          claim_id?: string | null;
          claim_until?: string | null;
          continuation?: Json | null;
          failure_count?: number;
          generation?: string | null;
          last_completed_at?: string | null;
          last_error?: Json | null;
          last_result?: Json | null;
          last_started_at?: string | null;
          last_success_at?: string | null;
          next_run_at?: string | null;
          updated_at?: string;
        };
        Update: {
          bucket_id?: string;
          claim_id?: string | null;
          claim_until?: string | null;
          continuation?: Json | null;
          failure_count?: number;
          generation?: string | null;
          last_completed_at?: string | null;
          last_error?: Json | null;
          last_result?: Json | null;
          last_started_at?: string | null;
          last_success_at?: string | null;
          next_run_at?: string | null;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "bucket_lifecycle_states_bucket_id_fkey";
            columns: ["bucket_id"];
            isOneToOne: true;
            referencedRelation: "buckets";
            referencedColumns: ["id"];
          },
        ];
      };
      buckets: {
        Row: {
          allowed_mime_types: string[] | null;
          avif_autodetection: boolean | null;
          created_at: string | null;
          file_size_limit: number | null;
          id: string;
          lifecycle_configuration: Json | null;
          lifecycle_configuration_generation: string | null;
          name: string;
          owner: string | null;
          owner_id: string | null;
          public: boolean | null;
          type: Database["storage"]["Enums"]["buckettype"];
          updated_at: string | null;
          versioning_status: string;
        };
        ComputedFields: never;
        Insert: {
          allowed_mime_types?: string[] | null;
          avif_autodetection?: boolean | null;
          created_at?: string | null;
          file_size_limit?: number | null;
          id: string;
          lifecycle_configuration?: Json | null;
          lifecycle_configuration_generation?: string | null;
          name: string;
          owner?: string | null;
          owner_id?: string | null;
          public?: boolean | null;
          type?: Database["storage"]["Enums"]["buckettype"];
          updated_at?: string | null;
          versioning_status?: string;
        };
        Update: {
          allowed_mime_types?: string[] | null;
          avif_autodetection?: boolean | null;
          created_at?: string | null;
          file_size_limit?: number | null;
          id?: string;
          lifecycle_configuration?: Json | null;
          lifecycle_configuration_generation?: string | null;
          name?: string;
          owner?: string | null;
          owner_id?: string | null;
          public?: boolean | null;
          type?: Database["storage"]["Enums"]["buckettype"];
          updated_at?: string | null;
          versioning_status?: string;
        };
        Relationships: [];
      };
      buckets_analytics: {
        Row: {
          created_at: string;
          deleted_at: string | null;
          format: string;
          id: string;
          name: string;
          type: Database["storage"]["Enums"]["buckettype"];
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          deleted_at?: string | null;
          format?: string;
          id?: string;
          name: string;
          type?: Database["storage"]["Enums"]["buckettype"];
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          deleted_at?: string | null;
          format?: string;
          id?: string;
          name?: string;
          type?: Database["storage"]["Enums"]["buckettype"];
          updated_at?: string;
        };
        Relationships: [];
      };
      buckets_vectors: {
        Row: {
          created_at: string;
          id: string;
          type: Database["storage"]["Enums"]["buckettype"];
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          created_at?: string;
          id: string;
          type?: Database["storage"]["Enums"]["buckettype"];
          updated_at?: string;
        };
        Update: {
          created_at?: string;
          id?: string;
          type?: Database["storage"]["Enums"]["buckettype"];
          updated_at?: string;
        };
        Relationships: [];
      };
      iceberg_namespaces: {
        Row: {
          bucket_name: string;
          catalog_id: string;
          created_at: string;
          id: string;
          metadata: NonNullable<Json>;
          name: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          bucket_name: string;
          catalog_id: string;
          created_at?: string;
          id?: string;
          metadata?: NonNullable<Json>;
          name: string;
          updated_at?: string;
        };
        Update: {
          bucket_name?: string;
          catalog_id?: string;
          created_at?: string;
          id?: string;
          metadata?: NonNullable<Json>;
          name?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "iceberg_namespaces_catalog_id_fkey";
            columns: ["catalog_id"];
            isOneToOne: false;
            referencedRelation: "buckets_analytics";
            referencedColumns: ["id"];
          },
        ];
      };
      iceberg_tables: {
        Row: {
          bucket_name: string;
          catalog_id: string;
          created_at: string;
          id: string;
          location: string;
          name: string;
          namespace_id: string;
          remote_table_id: string | null;
          shard_id: string | null;
          shard_key: string | null;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          bucket_name: string;
          catalog_id: string;
          created_at?: string;
          id?: string;
          location: string;
          name: string;
          namespace_id: string;
          remote_table_id?: string | null;
          shard_id?: string | null;
          shard_key?: string | null;
          updated_at?: string;
        };
        Update: {
          bucket_name?: string;
          catalog_id?: string;
          created_at?: string;
          id?: string;
          location?: string;
          name?: string;
          namespace_id?: string;
          remote_table_id?: string | null;
          shard_id?: string | null;
          shard_key?: string | null;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "iceberg_tables_catalog_id_fkey";
            columns: ["catalog_id"];
            isOneToOne: false;
            referencedRelation: "buckets_analytics";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "iceberg_tables_namespace_id_fkey";
            columns: ["namespace_id"];
            isOneToOne: false;
            referencedRelation: "iceberg_namespaces";
            referencedColumns: ["id"];
          },
        ];
      };
      lifecycle_abandoned_artifacts: {
        Row: {
          attempted_at: string;
          bucket_id: string;
          key: string;
          name: string;
          version: string | null;
        };
        ComputedFields: never;
        Insert: {
          attempted_at?: string;
          bucket_id: string;
          key: string;
          name: string;
          version?: string | null;
        };
        Update: {
          attempted_at?: string;
          bucket_id?: string;
          key?: string;
          name?: string;
          version?: string | null;
        };
        Relationships: [];
      };
      migrations: {
        Row: {
          executed_at: string | null;
          hash: string;
          id: number;
          name: string;
        };
        ComputedFields: never;
        Insert: {
          executed_at?: string | null;
          hash: string;
          id: number;
          name: string;
        };
        Update: {
          executed_at?: string | null;
          hash?: string;
          id?: number;
          name?: string;
        };
        Relationships: [];
      };
      objects: {
        Row: {
          archived_at: string | null;
          bucket_id: string | null;
          created_at: string | null;
          id: string;
          is_delete_marker: boolean;
          is_versioned: boolean;
          last_accessed_at: string | null;
          metadata: Json | null;
          name: string | null;
          owner: string | null;
          owner_id: string | null;
          path_tokens: string[] | null;
          updated_at: string | null;
          user_metadata: Json | null;
          version: string | null;
        };
        ComputedFields: never;
        Insert: {
          archived_at?: string | null;
          bucket_id?: string | null;
          created_at?: string | null;
          id?: string;
          is_delete_marker?: boolean;
          is_versioned?: boolean;
          last_accessed_at?: string | null;
          metadata?: Json | null;
          name?: string | null;
          owner?: string | null;
          owner_id?: string | null;
          path_tokens?: never;
          updated_at?: string | null;
          user_metadata?: Json | null;
          version?: string | null;
        };
        Update: {
          archived_at?: string | null;
          bucket_id?: string | null;
          created_at?: string | null;
          id?: string;
          is_delete_marker?: boolean;
          is_versioned?: boolean;
          last_accessed_at?: string | null;
          metadata?: Json | null;
          name?: string | null;
          owner?: string | null;
          owner_id?: string | null;
          path_tokens?: never;
          updated_at?: string | null;
          user_metadata?: Json | null;
          version?: string | null;
        };
        Relationships: [
          {
            foreignKeyName: "objects_bucketId_fkey";
            columns: ["bucket_id"];
            isOneToOne: false;
            referencedRelation: "buckets";
            referencedColumns: ["id"];
          },
        ];
      };
      s3_multipart_uploads: {
        Row: {
          bucket_id: string;
          created_at: string;
          id: string;
          in_progress_size: number;
          key: string;
          metadata: Json | null;
          owner_id: string | null;
          upload_signature: string;
          user_metadata: Json | null;
          version: string;
        };
        ComputedFields: never;
        Insert: {
          bucket_id: string;
          created_at?: string;
          id: string;
          in_progress_size?: number;
          key: string;
          metadata?: Json | null;
          owner_id?: string | null;
          upload_signature: string;
          user_metadata?: Json | null;
          version: string;
        };
        Update: {
          bucket_id?: string;
          created_at?: string;
          id?: string;
          in_progress_size?: number;
          key?: string;
          metadata?: Json | null;
          owner_id?: string | null;
          upload_signature?: string;
          user_metadata?: Json | null;
          version?: string;
        };
        Relationships: [
          {
            foreignKeyName: "s3_multipart_uploads_bucket_id_fkey";
            columns: ["bucket_id"];
            isOneToOne: false;
            referencedRelation: "buckets";
            referencedColumns: ["id"];
          },
        ];
      };
      s3_multipart_uploads_parts: {
        Row: {
          bucket_id: string;
          created_at: string;
          etag: string;
          id: string;
          key: string;
          owner_id: string | null;
          part_number: number;
          size: number;
          upload_id: string;
          version: string;
        };
        ComputedFields: never;
        Insert: {
          bucket_id: string;
          created_at?: string;
          etag: string;
          id?: string;
          key: string;
          owner_id?: string | null;
          part_number: number;
          size?: number;
          upload_id: string;
          version: string;
        };
        Update: {
          bucket_id?: string;
          created_at?: string;
          etag?: string;
          id?: string;
          key?: string;
          owner_id?: string | null;
          part_number?: number;
          size?: number;
          upload_id?: string;
          version?: string;
        };
        Relationships: [
          {
            foreignKeyName: "s3_multipart_uploads_parts_bucket_id_fkey";
            columns: ["bucket_id"];
            isOneToOne: false;
            referencedRelation: "buckets";
            referencedColumns: ["id"];
          },
          {
            foreignKeyName: "s3_multipart_uploads_parts_upload_id_fkey";
            columns: ["upload_id"];
            isOneToOne: false;
            referencedRelation: "s3_multipart_uploads";
            referencedColumns: ["id"];
          },
        ];
      };
      vector_indexes: {
        Row: {
          bucket_id: string;
          created_at: string;
          data_type: string;
          dimension: number;
          distance_metric: string;
          id: string;
          metadata_configuration: Json | null;
          name: string;
          updated_at: string;
        };
        ComputedFields: never;
        Insert: {
          bucket_id: string;
          created_at?: string;
          data_type: string;
          dimension: number;
          distance_metric: string;
          id?: string;
          metadata_configuration?: Json | null;
          name: string;
          updated_at?: string;
        };
        Update: {
          bucket_id?: string;
          created_at?: string;
          data_type?: string;
          dimension?: number;
          distance_metric?: string;
          id?: string;
          metadata_configuration?: Json | null;
          name?: string;
          updated_at?: string;
        };
        Relationships: [
          {
            foreignKeyName: "vector_indexes_bucket_id_fkey";
            columns: ["bucket_id"];
            isOneToOne: false;
            referencedRelation: "buckets_vectors";
            referencedColumns: ["id"];
          },
        ];
      };
    };
    Views: {
      [_ in never]: never;
    };
    Functions: {
      allow_any_operation: { Args: { expected_operations: string[] }; Returns: boolean };
      allow_only_operation: { Args: { expected_operation: string }; Returns: boolean };
      can_insert_object: {
        Args: { bucketid: string; metadata: Json; name: string; owner: string };
        Returns: undefined;
      };
      delete_lifecycle_objects: {
        Args: { object_ids: string[] };
        Returns: {
          id: string;
          is_delete_marker: boolean;
          metadata: Json;
        }[];
      };
      extension: { Args: { name: string }; Returns: string };
      filename: { Args: { name: string }; Returns: string };
      foldername: { Args: { name: string }; Returns: string[] };
      get_common_prefix: {
        Args: { p_delimiter: string; p_key: string; p_prefix: string };
        Returns: string;
      };
      get_size_by_bucket: {
        Args: { delete_markers?: string; noncurrent_versions?: string };
        Returns: {
          bucket_id: string;
          size: number;
        }[];
      };
      list_multipart_uploads_with_delimiter: {
        Args: {
          bucket_id: string;
          delimiter_param: string;
          max_keys?: number;
          next_key_token?: string;
          next_upload_token?: string;
          prefix_param: string;
          raw_prefix_param?: string;
        };
        Returns: {
          created_at: string;
          id: string;
          key: string;
        }[];
      };
      list_objects_with_delimiter: {
        Args: {
          _bucket_id: string;
          delete_markers?: string;
          delimiter_param: string;
          max_keys?: number;
          next_token?: string;
          next_token_archived_at?: string;
          next_token_version?: string;
          noncurrent_versions?: string;
          prefix_param: string;
          sort_order?: string;
          start_after?: string;
        };
        Returns: {
          archived_at: string;
          created_at: string;
          id: string;
          is_delete_marker: boolean;
          is_versioned: boolean;
          last_accessed_at: string;
          metadata: Json;
          name: string;
          updated_at: string;
          version: string;
        }[];
      };
      operation: { Args: Record<PropertyKey, never>; Returns: string };
      reconcile_lifecycle_state: {
        Args: { policy_changed: boolean; target_bucket_id: string };
        Returns: undefined;
      };
      search: {
        Args: {
          bucketname: string;
          delete_markers?: string;
          levels?: number;
          limits?: number;
          noncurrent_versions?: string;
          offsets?: number;
          prefix: string;
          search?: string;
          sortcolumn?: string;
          sortorder?: string;
        };
        Returns: {
          archived_at: string;
          created_at: string;
          id: string;
          is_delete_marker: boolean;
          is_versioned: boolean;
          last_accessed_at: string;
          metadata: Json;
          name: string;
          updated_at: string;
          version: string;
        }[];
      };
      search_by_timestamp: {
        Args: {
          delete_markers?: string;
          noncurrent_versions?: string;
          p_bucket_id: string;
          p_level: number;
          p_limit: number;
          p_prefix: string;
          p_sort_column: string;
          p_sort_column_after: string;
          p_sort_order: string;
          p_start_after: string;
          p_start_after_version?: string;
        };
        Returns: {
          archived_at: string;
          created_at: string;
          id: string;
          is_delete_marker: boolean;
          is_versioned: boolean;
          key: string;
          last_accessed_at: string;
          metadata: Json;
          name: string;
          updated_at: string;
          version: string;
        }[];
      };
      search_v2: {
        Args: {
          bucket_name: string;
          delete_markers?: string;
          levels?: number;
          limits?: number;
          noncurrent_versions?: string;
          prefix: string;
          sort_column?: string;
          sort_column_after?: string;
          sort_order?: string;
          start_after?: string;
          start_after_archived_at?: string;
          start_after_is_continuation?: boolean;
          start_after_version?: string;
        };
        Returns: {
          archived_at: string;
          created_at: string;
          id: string;
          is_delete_marker: boolean;
          is_versioned: boolean;
          key: string;
          last_accessed_at: string;
          metadata: Json;
          name: string;
          updated_at: string;
          version: string;
        }[];
      };
    };
    Enums: {
      buckettype: "STANDARD" | "ANALYTICS" | "VECTOR";
    };
    CompositeTypes: {
      [_ in never]: never;
    };
  };
};

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">;

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">];

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R;
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R;
      }
      ? R
      : never
    : never;

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I;
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I;
      }
      ? I
      : never
    : never;

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U;
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U;
      }
      ? U
      : never
    : never;

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never;

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals;
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never;

export const Constants = {
  billing: {
    Enums: {},
  },
  crm: {
    Enums: {},
  },
  public: {
    Enums: {
      log_level: ["info", "warning", "error"],
      role: ["owner", "admin", "member"],
      service: ["whatsapp", "instagram", "local", "slack", "discord", "teams", "whatsapp-web"],
      webhook_operation: ["insert", "update"],
      webhook_table: [
        "messages",
        "conversations",
        "organizations_addresses",
        "contacts_addresses",
        "logs",
      ],
    },
  },
  storage: {
    Enums: {
      buckettype: ["STANDARD", "ANALYTICS", "VECTOR"],
    },
  },
} as const;
